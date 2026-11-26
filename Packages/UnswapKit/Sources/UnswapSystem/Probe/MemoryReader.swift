import Darwin
import Foundation
import Synchronization
import UnswapCore

public final class MemoryReader: MemorySource, Sendable {
    private struct Cache: Sendable {
        var host: mach_port_t = 0
        var pageSize: UInt64 = 0
        var totalBytes: UInt64 = 0
        var swapMIB: [Int32] = []
        var pressureMIB: [Int32] = []
        var levelMIB: [Int32] = []
        var initialized = false
    }

    private let cache = Mutex(Cache())

    public init() {}

    deinit {
        cache.withLock { state in
            if state.host != 0 {
                mach_port_deallocate(mach_task_self_, state.host)
                state.host = 0
            }
        }
    }

    public func read() async throws -> MemoryStats {
        try cache.withLock { state in
            try Self.initializeIfNeeded(&state)
            let statistics = try Self.readVMStatistics(host: state.host)

            var swap = xsw_usage()
            var pressureLevel: Int32 = 0
            try Self.readSysctl(mib: state.swapMIB, fallbackName: "vm.swapusage", into: &swap)
            try Self.readSysctl(
                mib: state.pressureMIB, fallbackName: "kern.memorystatus_vm_pressure_level", into: &pressureLevel
            )

            let breakdown = Self.memoryBreakdown(statistics, pageSize: state.pageSize, totalBytes: state.totalBytes)

            let pressure: MemoryStats.Pressure
            switch pressureLevel {
            case 4: pressure = .critical
            case 2: pressure = .warning
            default: pressure = .normal
            }

            let pressurePercent = Self.computePressurePercent(state: state, statistics: statistics)
            return MemoryStats(
                totalBytes: state.totalBytes,
                usedBytes: state.totalBytes - breakdown.availableBytes,
                swapUsedBytes: swap.xsu_used,
                pressure: pressure,
                pressurePercent: pressurePercent,
                breakdown: breakdown
            )
        }
    }

    static func memoryBreakdown(
        _ statistics: vm_statistics64_data_t, pageSize: UInt64, totalBytes: UInt64
    ) -> MemoryStats.Breakdown {
        let wired = saturatingBytes(pages: UInt64(statistics.wire_count), pageSize: pageSize, limit: totalBytes)
        let compressed = saturatingBytes(
            pages: UInt64(statistics.compressor_page_count), pageSize: pageSize, limit: totalBytes - wired
        )
        // Estimate app memory from resident anonymous pages, excluding purgeable pages.
        let internalPages = UInt64(statistics.internal_page_count)
        let purgeable = min(internalPages, UInt64(statistics.purgeable_count))
        let app = saturatingBytes(
            pages: internalPages - purgeable, pageSize: pageSize, limit: totalBytes - wired - compressed
        )

        return MemoryStats.Breakdown(
            appBytes: app,
            wiredBytes: wired,
            compressedBytes: compressed,
            availableBytes: totalBytes - wired - compressed - app
        )
    }

    private static func saturatingBytes(pages: UInt64, pageSize: UInt64, limit: UInt64) -> UInt64 {
        let (bytes, overflow) = pages.multipliedReportingOverflow(by: pageSize)
        return overflow ? limit : min(limit, bytes)
    }

    private static func initializeIfNeeded(_ state: inout Cache) throws {
        guard !state.initialized else { return }
        if state.host == 0 { state.host = mach_host_self() }
        if state.pageSize == 0 {
            var pageSize: vm_size_t = 0
            let pageSizeResult = host_page_size(state.host, &pageSize)
            guard pageSizeResult == KERN_SUCCESS else {
                throw NSError(domain: NSMachErrorDomain, code: Int(pageSizeResult))
            }
            state.pageSize = UInt64(pageSize)
        }
        if state.totalBytes == 0 {
            var totalBytes: UInt64 = 0
            try readSysctlByName("hw.memsize", into: &totalBytes)
            state.totalBytes = totalBytes
        }
        if state.swapMIB.isEmpty { state.swapMIB = resolveMIB("vm.swapusage") }
        if state.pressureMIB.isEmpty { state.pressureMIB = resolveMIB("kern.memorystatus_vm_pressure_level") }
        if state.levelMIB.isEmpty { state.levelMIB = resolveMIB("kern.memorystatus_level") }
        state.initialized = true
    }

    private static func readVMStatistics(host: mach_port_t) throws -> vm_statistics64_data_t {
        var statistics = vm_statistics64_data_t()
        let capacity = MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &statistics) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw NSError(domain: NSMachErrorDomain, code: Int(result))
        }
        return statistics
    }

    private static func computePressurePercent(state: Cache, statistics: vm_statistics64_data_t) -> Int {
        var memoryLevel: Int32 = 0
        if (try? readSysctl(
            mib: state.levelMIB, fallbackName: "kern.memorystatus_level", into: &memoryLevel
        )) != nil {
            return min(100, max(0, 100 - Int(memoryLevel)))
        }
        guard state.totalBytes > 0 else { return 0 }
        let wired = Double(statistics.wire_count) * Double(state.pageSize)
        let compressed = Double(statistics.compressor_page_count) * Double(state.pageSize)
        let ratio = (wired + compressed) / Double(state.totalBytes) * 100
        guard ratio.isFinite else { return 100 }
        return Int(min(100.0, max(0.0, ratio.rounded())))
    }

    private static func resolveMIB(_ name: String) -> [Int32] {
        var length = 0
        guard sysctlnametomib(name, nil, &length) == 0, length > 0 else { return [] }
        var mib = [Int32](repeating: 0, count: length)
        guard sysctlnametomib(name, &mib, &length) == 0 else { return [] }
        return Array(mib.prefix(length))
    }

    private static func readSysctl<T>(mib: [Int32], fallbackName: String, into value: inout T) throws {
        if mib.isEmpty {
            try readSysctlByName(fallbackName, into: &value)
            return
        }
        var size = MemoryLayout<T>.size
        var mutableMIB = mib
        let result = withUnsafeMutableBytes(of: &value) {
            sysctl(&mutableMIB, u_int(mutableMIB.count), $0.baseAddress, &size, nil, 0)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard size == MemoryLayout<T>.size else { throw POSIXError(.EIO) }
    }

    private static func readSysctlByName<T>(_ name: String, into value: inout T) throws {
        var size = MemoryLayout<T>.size
        let result = withUnsafeMutableBytes(of: &value) {
            sysctlbyname(name, $0.baseAddress, &size, nil, 0)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard size == MemoryLayout<T>.size else { throw POSIXError(.EIO) }
    }
}

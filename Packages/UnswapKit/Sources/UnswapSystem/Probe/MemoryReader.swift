import Darwin
import Foundation
import UnswapCore

public struct MemoryReader: MemorySource {
    public init() {}

    public func read() async throws -> MemoryStats {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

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
        var pageSize: vm_size_t = 0
        let pageSizeResult = host_page_size(host, &pageSize)
        guard pageSizeResult == KERN_SUCCESS else {
            throw NSError(domain: NSMachErrorDomain, code: Int(pageSizeResult))
        }

        var totalBytes: UInt64 = 0
        var swap = xsw_usage()
        var pressureLevel: Int32 = 0
        try readSysctl("hw.memsize", into: &totalBytes)
        try readSysctl("vm.swapusage", into: &swap)
        try readSysctl("kern.memorystatus_vm_pressure_level", into: &pressureLevel)

        let residentPages = UInt64(statistics.active_count) + UInt64(statistics.inactive_count)
            + UInt64(statistics.speculative_count) + UInt64(statistics.wire_count)
            + UInt64(statistics.compressor_page_count)
        let reclaimablePages = UInt64(statistics.external_page_count) + UInt64(statistics.purgeable_count)
        let usedPages = residentPages - min(residentPages, reclaimablePages)

        let pressure: MemoryStats.Pressure
        switch pressureLevel {
        case 4: pressure = .critical
        case 2: pressure = .warning
        default: pressure = .normal
        }
        return MemoryStats(
            totalBytes: totalBytes,
            usedBytes: usedPages * UInt64(pageSize),
            swapUsedBytes: swap.xsu_used,
            pressure: pressure
        )
    }

    private func readSysctl<T>(_ name: String, into value: inout T) throws {
        var size = MemoryLayout<T>.size
        let result = withUnsafeMutableBytes(of: &value) {
            sysctlbyname(name, $0.baseAddress, &size, nil, 0)
        }
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard size == MemoryLayout<T>.size else { throw POSIXError(.EIO) }
    }
}

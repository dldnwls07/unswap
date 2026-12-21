import Darwin
import Foundation
import IOKit

/// Snapshot of static Mac hardware, OS, and boot volume specifications read via system APIs.
public struct HardwareSummary: Sendable, Equatable {
    /// CPU core cluster exposed by Darwin `hw.perflevelN.*` sysctls.
    public struct CoreTier: Sendable, Equatable, Hashable {
        public let name: String
        public let count: Int

        public init(name: String, count: Int) {
            self.name = name
            self.count = count
        }
    }

    /// Processor brand and core topology details.
    public struct Processor: Sendable, Equatable {
        public let chipName: String
        public let physicalCores: Int
        public let logicalCores: Int
        public let coreTiers: [CoreTier]

        public init(
            chipName: String,
            physicalCores: Int,
            logicalCores: Int,
            coreTiers: [CoreTier]
        ) {
            self.chipName = chipName
            self.physicalCores = physicalCores
            self.logicalCores = logicalCores
            self.coreTiers = coreTiers
        }
    }

    /// Boot volume name and capacity metrics.
    public struct Disk: Sendable, Equatable {
        public let name: String
        public let totalBytes: UInt64
        public let availableBytes: UInt64

        public init(name: String, totalBytes: UInt64, availableBytes: UInt64) {
            self.name = name
            self.totalBytes = totalBytes
            self.availableBytes = availableBytes
        }
    }

    /// Elapsed system uptime broken down into days, hours, and minutes.
    public struct UptimeDuration: Sendable, Equatable {
        public let days: Int
        public let hours: Int
        public let minutes: Int

        public init(days: Int, hours: Int, minutes: Int) {
            self.days = days
            self.hours = hours
            self.minutes = minutes
        }
    }

    public let modelName: String
    public let modelIdentifier: String?
    public let osVersion: String
    public let totalMemoryBytes: UInt64
    public let processor: Processor
    public let disk: Disk
    public let bootTime: Date?

    public var chipName: String { processor.chipName }
    public var physicalCores: Int { processor.physicalCores }
    public var logicalCores: Int { processor.logicalCores }
    public var coreTiers: [CoreTier] { processor.coreTiers }
    public var diskName: String { disk.name }
    public var diskTotalBytes: UInt64 { disk.totalBytes }
    public var diskAvailableBytes: UInt64 { disk.availableBytes }

    public init(
        modelName: String,
        modelIdentifier: String? = nil,
        osVersion: String,
        totalMemoryBytes: UInt64,
        processor: Processor,
        disk: Disk,
        bootTime: Date? = nil
    ) {
        self.modelName = modelName
        self.modelIdentifier = modelIdentifier
        self.osVersion = osVersion
        self.totalMemoryBytes = totalMemoryBytes
        self.processor = processor
        self.disk = disk
        self.bootTime = bootTime
    }
}

/// Reads Mac hardware and OS metadata using pure Darwin, IOKit, and Foundation APIs.
public enum HardwareInfoReader: Sendable {
    /// Collects current hardware, OS, and boot disk information without spawning subprocesses.
    public static func read() -> HardwareSummary {
        let modelIdentifier = sysctlString("hw.model")
        let modelName = readProductName() ?? modelIdentifier ?? "Mac"
        let chipName = sysctlString("machdep.cpu.brand_string") ?? sysctlString("hw.machine") ?? "Apple Silicon"
        let physicalCores = max(sysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount, 1)
        let logicalCores = max(sysctlInt("hw.ncpu") ?? ProcessInfo.processInfo.processorCount, 1)
        let totalMemoryBytes = sysctlUInt64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory

        return HardwareSummary(
            modelName: modelName,
            modelIdentifier: modelIdentifier,
            osVersion: readOSVersion(),
            totalMemoryBytes: totalMemoryBytes,
            processor: HardwareSummary.Processor(
                chipName: chipName,
                physicalCores: physicalCores,
                logicalCores: logicalCores,
                coreTiers: readCoreTiers()
            ),
            disk: readDiskInfo(),
            bootTime: readBootTime()
        )
    }

    /// Parses a NUL-terminated UTF-8 byte buffer from `hw.model` into a trimmed identifier.
    public static func parseModelIdentifier<S: Sequence>(_ bytes: S) -> String? where S.Element == UInt8 {
        decodeCString(bytes)
    }

    /// Converts a `kern.boottime` `timeval` struct to a `Date` if valid.
    public static func parseBootTime(_ bootTimeval: timeval) -> Date? {
        guard bootTimeval.tv_sec > 0,
              bootTimeval.tv_usec >= 0,
              bootTimeval.tv_usec < 1_000_000 else {
            return nil
        }
        let interval = TimeInterval(bootTimeval.tv_sec) + TimeInterval(bootTimeval.tv_usec) / 1_000_000
        return Date(timeIntervalSince1970: interval)
    }

    /// Computes non-negative elapsed uptime components between `bootTime` and `now`.
    public static func uptime(since bootTime: Date, now: Date = Date()) -> HardwareSummary.UptimeDuration {
        let totalMinutes = max(0, Int(now.timeIntervalSince(bootTime) / 60))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        return HardwareSummary.UptimeDuration(days: days, hours: hours, minutes: minutes)
    }

    private static func readBootTime() -> Date? {
        var bootTimeval = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &bootTimeval, &size, nil, 0) == 0,
              size == MemoryLayout<timeval>.size else {
            return nil
        }
        return parseBootTime(bootTimeval)
    }

    private static func readProductName() -> String? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard entry != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(entry) }

        guard let raw = IORegistryEntryCreateCFProperty(
            entry,
            "product-name" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? Data else {
            return nil
        }
        return decodeCString(raw)
    }

    private static func readCoreTiers() -> [HardwareSummary.CoreTier] {
        let levelCount = min(max(sysctlInt("hw.nperflevels") ?? 2, 0), 4)
        var tiers: [HardwareSummary.CoreTier] = []
        for index in 0..<levelCount {
            guard let name = sysctlString("hw.perflevel\(index).name"),
                  let cores = sysctlInt("hw.perflevel\(index).physicalcpu"),
                  cores > 0 else {
                continue
            }
            tiers.append(HardwareSummary.CoreTier(name: name, count: cores))
        }
        return tiers
    }

    private static func readOSVersion() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        if version.patchVersion > 0 {
            return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        }
        return "\(version.majorVersion).\(version.minorVersion)"
    }

    /// Boot volume capacity snapshot, safe to call from background tasks.
    public static func readDiskInfo() -> HardwareSummary.Disk {
        autoreleasepool {
            let rootURL = URL(fileURLWithPath: "/")
            let keys: Set<URLResourceKey> = [
                .volumeNameKey,
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ]
            guard let values = try? rootURL.resourceValues(forKeys: keys) else {
                return HardwareSummary.Disk(name: "Macintosh HD", totalBytes: 0, availableBytes: 0)
            }
            let name = values.volumeName ?? "Macintosh HD"
            let total = UInt64(max(values.volumeTotalCapacity ?? 0, 0))
            let availableRaw = values.volumeAvailableCapacityForImportantUsage
                ?? Int64(values.volumeAvailableCapacity ?? 0)
            let available = UInt64(max(availableRaw, 0))
            return HardwareSummary.Disk(name: name, totalBytes: total, availableBytes: available)
        }
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return decodeCString(buffer.prefix(size))
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0,
              size == MemoryLayout<Int32>.size else {
            return nil
        }
        return Int(value)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0,
              size == MemoryLayout<UInt64>.size else {
            return nil
        }
        return value
    }

    private static func decodeCString<S: Sequence>(_ bytes: S) -> String? where S.Element == UInt8 {
        let trimmedBytes = Array(bytes.prefix { $0 != 0 })
        guard let value = String(bytes: trimmedBytes, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !value.isEmpty else {
            return nil
        }
        return value
    }
}

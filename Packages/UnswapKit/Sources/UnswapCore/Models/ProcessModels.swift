// Shared contract between UnswapCore and UnswapSystem (Notion 02 · 데이터 모델).
// Change only with the coordinator: both workers build against these types.

public typealias PID = Int32

public struct ProcessIdentity: Hashable, Sendable, Codable {
    public let pid: PID
    /// Start time in integer µs (proc_bsdinfo sec * 1_000_000 + usec). Guards against PID reuse.
    public let startMicros: UInt64

    public init(pid: PID, startMicros: UInt64) {
        self.pid = pid
        self.startMicros = startMicros
    }
}

/// Immutable result of one scan for one process.
public struct ProcessSnapshot: Sendable, Hashable {
    public let id: ProcessIdentity
    public let parentPID: PID
    public let executablePath: String
    /// argv only (environment discarded). Empty until collected for candidates.
    public let arguments: [String]
    /// Cumulative CPU time, already converted from mach ticks to ns.
    public let cpuTime: Duration
    /// Cumulative disk I/O bytes (read + written).
    public let diskIOBytes: UInt64
    public let physFootprint: UInt64
    public let listeningPorts: [UInt16]
    public let establishedConnections: Int
    /// ESTABLISHED connections whose local port is one of `listeningPorts` (clients connected to
    /// this process). Gate 0: idle Gradle holds ~18 outbound connections, so the total is not an
    /// activity signal for daemons; inbound is.
    public let inboundConnections: Int

    public init(
        id: ProcessIdentity, parentPID: PID, executablePath: String, arguments: [String],
        cpuTime: Duration, diskIOBytes: UInt64, physFootprint: UInt64,
        listeningPorts: [UInt16], establishedConnections: Int, inboundConnections: Int = 0
    ) {
        self.id = id
        self.parentPID = parentPID
        self.executablePath = executablePath
        self.arguments = arguments
        self.cpuTime = cpuTime
        self.diskIOBytes = diskIOBytes
        self.physFootprint = physFootprint
        self.listeningPorts = listeningPorts
        self.establishedConnections = establishedConnections
        self.inboundConnections = inboundConnections
    }

    /// Executable file name ("java", "node"), the RuleRegistry index key.
    public var executableName: String {
        executablePath.split(separator: "/").last.map(String.init) ?? executablePath
    }
}

public struct MemoryStats: Sendable, Hashable, Codable {
    public enum Pressure: String, Sendable, Codable { case normal, warning, critical }

    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let swapUsedBytes: UInt64
    public let pressure: Pressure

    public init(totalBytes: UInt64, usedBytes: UInt64, swapUsedBytes: UInt64, pressure: Pressure) {
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.swapUsedBytes = swapUsedBytes
        self.pressure = pressure
    }
}

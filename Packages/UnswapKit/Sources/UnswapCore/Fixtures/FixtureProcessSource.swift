// Replays recorded scans as a ProcessSource (fixture schema 1).
import Foundation

public actor FixtureProcessSource: ProcessSource {
    public struct Process: Codable, Sendable {
        public let pid: PID
        public let ppid: PID
        public let startMicros: UInt64
        public let exe: String
        public let argv: [String]
        public let cpuNs: Int64
        public let ioBytes: UInt64
        public let footprint: UInt64
        public let listen: [UInt16]
        public let established: Int
        /// ESTABLISHED on the process's own LISTEN ports. Optional in schema 1 (default 0).
        public let inbound: Int?
        /// Optional in schema 1 (default true, so never an orphan).
        public let mayBeService: Bool?
    }

    struct File: Codable {
        let schema: Int
        let steps: [FixtureStep]
    }

    public nonisolated let steps: [FixtureStep]
    private var index = 0

    public init(json: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: json)
        guard file.schema == 1, !file.steps.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "schema 1 with steps"))
        }
        steps = file.steps
    }

    /// Returns the current step and advances; repeats the last step once exhausted.
    public func snapshot(argvFor selector: ArgvSelector) -> [ProcessSnapshot] {
        let step = steps[min(index, steps.count - 1)]
        index += 1
        return step.processes.map { proc in
            let name = (proc.exe.split(separator: "/").last.map(String.init) ?? proc.exe).lowercased()
            return ProcessSnapshot(
                id: ProcessIdentity(pid: proc.pid, startMicros: proc.startMicros), parentPID: proc.ppid,
                executablePath: proc.exe, arguments: selector.matches(name) ? proc.argv : [],
                cpuTime: .nanoseconds(proc.cpuNs), diskIOBytes: proc.ioBytes, physFootprint: proc.footprint,
                listeningPorts: proc.listen, establishedConnections: proc.established,
                inboundConnections: proc.inbound ?? 0, mayBeService: proc.mayBeService ?? true)
        }
    }
}

/// One recorded scan. Top-level to keep CodingKeys within SwiftLint's nesting limit.
public struct FixtureStep: Codable, Sendable {
    /// Seconds since the first step. Fixtures assume no sleep between steps.
    public let seconds: Double
    public let processes: [FixtureProcessSource.Process]

    enum CodingKeys: String, CodingKey {
        case seconds = "t"
        case processes
    }
}

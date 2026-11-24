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
    }

    public struct Step: Codable, Sendable {
        /// Seconds since the first step. Fixtures assume no sleep between steps.
        public let t: Double
        public let processes: [Process]
    }

    struct File: Codable {
        let schema: Int
        let steps: [Step]
    }

    public nonisolated let steps: [Step]
    private var index = 0

    public init(json: Data) throws {
        let file = try JSONDecoder().decode(File.self, from: json)
        guard file.schema == 1, !file.steps.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "schema 1 with steps"))
        }
        steps = file.steps
    }

    /// Returns the current step and advances; repeats the last step once exhausted.
    public func snapshot(argvFor executableNames: Set<String>) -> [ProcessSnapshot] {
        let step = steps[min(index, steps.count - 1)]
        index += 1
        return step.processes.map { p in
            let name = (p.exe.split(separator: "/").last.map(String.init) ?? p.exe).lowercased()
            return ProcessSnapshot(
                id: ProcessIdentity(pid: p.pid, startMicros: p.startMicros), parentPID: p.ppid,
                executablePath: p.exe, arguments: executableNames.contains(name) ? p.argv : [],
                cpuTime: .nanoseconds(p.cpuNs), diskIOBytes: p.ioBytes, physFootprint: p.footprint,
                listeningPorts: p.listen, establishedConnections: p.established,
                inboundConnections: p.inbound ?? 0)
        }
    }
}

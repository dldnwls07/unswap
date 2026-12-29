import Foundation
import Synchronization
import Testing
@testable import UnswapCore

func reading(_ continuous: Double, awake: Double? = nil) -> TimeReading {
    TimeReading(wall: .seconds(1_764_000_000 + continuous), continuous: .seconds(continuous),
                suspending: .seconds(awake ?? continuous))
}

final class MutableSettings: SettingsSource {
    private let value = Mutex(CoreSettings())
    func current() -> CoreSettings { value.withLock { $0 } }
    func set(_ settings: CoreSettings) { value.withLock { $0 = settings } }
}

final class FakeTimeSource: TimeSource {
    private let current: Mutex<TimeReading>
    init(_ start: TimeReading = reading(0)) { current = Mutex(start) }
    func now() -> TimeReading { current.withLock { $0 } }
    func set(_ newReading: TimeReading) { current.withLock { $0 = newReading } }
}

let fixtureNames = [
    "gradle-idle", "gradle-building", "kotlin-with-active-gradle", "gradle-10",
    "mcp-orphan", "dev-server-orphan", "node-server", "unknown-java"
]

func fixture(_ name: String) throws -> FixtureProcessSource {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try FixtureProcessSource(json: Data(contentsOf: url))
}

/// Runs every step of a fixture; returns per-step states keyed by pid.
func replay(_ name: String, settings: CoreSettings = CoreSettings()) async throws -> [[PID: ProcessState]] {
    let source = try fixture(name)
    let clock = FakeTimeSource()
    var engine = Engine()
    var result: [[PID: ProcessState]] = []
    for step in source.steps {
        clock.set(reading(step.seconds))
        let states = try await engine.scan(source, time: clock, settings: settings)
        result.append(Dictionary(uniqueKeysWithValues: states.map { ($0.key.pid, $0.value) }))
    }
    return result
}

func gradleDaemon(pid: PID = 4101, start: UInt64 = 1, version: String = "8.10.2", cpu: Duration = .zero,
                  ioBytes: UInt64 = 0, inbound: Int = 0) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: start), parentPID: 1,
        executablePath: "/usr/bin/java",
        arguments: ["java", "-Xmx512m", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", version],
        cpuTime: cpu, diskIOBytes: ioBytes, physFootprint: 0, listeningPorts: [54123],
        establishedConnections: 18, inboundConnections: inbound)
}

extension ProcessState {
    var isSafe: Bool { if case .safeToClean = self { true } else { false } }
    var isActive: Bool { if case .active = self { true } else { false } }
    var isIdleOrSafe: Bool {
        switch self {
        case .idle, .safeToClean: true
        default: false
        }
    }
}

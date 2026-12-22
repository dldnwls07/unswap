import Foundation
import Synchronization
import Testing
@testable import UnswapCore

private final class StubHistoryStore: HistoryStore, Sendable {
    private let entries = Mutex<[CleanupHistoryEntry]>([])

    func append(_ entry: CleanupHistoryEntry) async throws {
        entries.withLock { $0.append(entry) }
    }

    func recent(limit: Int) async throws -> [CleanupHistoryEntry] {
        entries.withLock { Array($0.reversed().prefix(max(0, limit))) }
    }
}

private final class SequenceProcessSource: ProcessSource, Sendable {
    private let snapshots: Mutex<[ProcessSnapshot]>

    init(_ snapshots: [ProcessSnapshot]) {
        self.snapshots = Mutex(snapshots)
    }

    func set(_ next: [ProcessSnapshot]) {
        snapshots.withLock { $0 = next }
    }

    func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] {
        snapshots.withLock { $0 }
    }
}

private func sizedGradle(
    pid: PID,
    start: UInt64,
    footprint: UInt64
) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: start),
        parentPID: 1,
        executablePath: "/Users/dev/secret/jdk/bin/java",
        arguments: ["java", "-Xmx2g", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.10.2"],
        cpuTime: .zero,
        diskIOBytes: 0,
        physFootprint: footprint,
        listeningPorts: [54123],
        establishedConnections: 2,
        inboundConnections: 0,
        workingDirectory: "/Users/dev/private-repo"
    )
}

@Test func cleanupRecorderMeasuresReclaimedBytesWithoutRespawn() async throws {
    let target = sizedGradle(pid: 4101, start: 100, footprint: 600_000_000)
    let source = SequenceProcessSource([])
    let store = StubHistoryStore()
    let clock = FakeTimeSource(reading(120))
    let recordedDelay = Mutex<Duration?>(nil)

    let recorder = CleanupRecorder(
        source: source,
        time: clock,
        history: store,
        sleeper: { delay in
            recordedDelay.withLock { $0 = delay }
        }
    )

    let entry = await recorder.measureAndRecord(
        result: .exited(target.id, .gradle),
        beforeSnapshots: [target],
        settings: CoreSettings(),
        measureDelay: .seconds(10)
    )

    #expect(recordedDelay.withLock { $0 } == .seconds(10))
    #expect(entry.outcome == .exited)
    #expect(entry.beforeMemoryBytes == 600_000_000)
    #expect(entry.reclaimedMemoryBytes == 600_000_000)
    #expect(!entry.respawned)
    #expect(entry.measuredAfterSeconds == 10)
    let recent = try await store.recent(limit: 10)
    #expect(recent == [entry])
}

@Test func cleanupRecorderDetectsRespawnAndIgnoresPreExistingSibling() async throws {
    let target = sizedGradle(pid: 4101, start: 100, footprint: 500_000_000)
    let sibling = sizedGradle(pid: 4102, start: 200, footprint: 300_000_000)
    let source = SequenceProcessSource([sibling])
    let store = StubHistoryStore()
    let recorder = CleanupRecorder(
        source: source,
        time: FakeTimeSource(reading(200)),
        history: store,
        sleeper: { _ in }
    )

    let firstEntry = await recorder.measureAndRecord(
        result: .exited(target.id, .gradle),
        beforeSnapshots: [target, sibling],
        settings: CoreSettings(),
        measureDelay: .seconds(10)
    )
    #expect(!firstEntry.respawned)
    #expect(firstEntry.reclaimedMemoryBytes == 500_000_000)

    let respawned = sizedGradle(pid: 4999, start: 999, footprint: 150_000_000)
    source.set([sibling, respawned])
    let secondEntry = await recorder.measureAndRecord(
        result: .exited(target.id, .gradle),
        beforeSnapshots: [target, sibling],
        settings: CoreSettings(),
        measureDelay: .seconds(10)
    )
    #expect(secondEntry.respawned)
    #expect(secondEntry.reclaimedMemoryBytes == 350_000_000)
}

@Test func cleanupRecorderSkipsDelayForNonExitAndOmitsPathsAndArgs() async throws {
    let target = sizedGradle(pid: 4101, start: 100, footprint: 420_000_000)
    let slept = Mutex(false)
    let store = StubHistoryStore()
    let recorder = CleanupRecorder(
        source: SequenceProcessSource([target]),
        time: FakeTimeSource(reading(300)),
        history: store,
        sleeper: { _ in slept.withLock { $0 = true } }
    )

    let skippedEntry = await recorder.measureAndRecord(
        result: .skipped(target.id, .gradle, .protected),
        beforeSnapshots: [target],
        settings: CoreSettings()
    )
    #expect(slept.withLock { !$0 })
    #expect(skippedEntry.outcome == .skipped)
    #expect(skippedEntry.skipReasonCode == "protected")
    #expect(skippedEntry.measurement == nil)

    let data = try JSONEncoder().encode(skippedEntry)
    let encoded = try #require(String(bytes: data, encoding: .utf8))
    #expect(!encoded.contains("/Users/dev/"))
    #expect(!encoded.contains("GradleDaemon"))
    #expect(!encoded.contains("private-repo"))
    #expect(!encoded.contains("executablePath"))
    #expect(!encoded.contains("workingDirectory"))
    #expect(!encoded.contains("arguments"))
}

@Test func manualCandidateAllowsQuietSupportedGradleAndBlocksAllUnsafeCases() async throws {
    let idleSource = try fixture("gradle-idle")
    var engine = Engine()
    let clock = FakeTimeSource()
    var step3State: ProcessState?
    for (index, step) in idleSource.steps.enumerated() {
        clock.set(reading(step.seconds))
        let states = try await engine.scan(idleSource, time: clock, settings: CoreSettings())
        if index == 3 {
            step3State = states.first?.value
            #expect(engine.manualCandidates.count == 1)
            #expect(engine.manualCandidates.values.first?.identity.pid == 4101)
        }
    }
    #expect(step3State == .idle(idleFor: .seconds(90), candidate: true))

    // An orphaned, portless MCP server is the one detect-only process offered for manual cleanup.
    let orphanSource = try fixture("mcp-orphan")
    var orphanEngine = Engine()
    for step in orphanSource.steps {
        clock.set(reading(step.seconds))
        _ = try await orphanEngine.scan(orphanSource, time: clock, settings: CoreSettings())
    }
    #expect(orphanEngine.manualCandidates.keys.map(\.pid) == [5230])

    for name in ["gradle-building", "gradle-10", "node-server", "unknown-java"] {
        let source = try fixture(name)
        var fixtureEngine = Engine()
        for step in source.steps {
            clock.set(reading(step.seconds))
            _ = try await fixtureEngine.scan(source, time: clock, settings: CoreSettings())
            #expect(fixtureEngine.manualCandidates.isEmpty, "\(name) unexpectedly allowed manual cleanup")
        }
    }

    var protectedEngine = Engine()
    let protectedSettings = CoreSettings(protectedTools: [.gradle])
    for step in idleSource.steps {
        clock.set(reading(step.seconds))
        _ = try await protectedEngine.scan(idleSource, time: clock, settings: protectedSettings)
        #expect(protectedEngine.manualCandidates.isEmpty)
    }

    var wakeEngine = Engine()
    let wakeClock = FakeTimeSource()
    let daemon = gradleDaemon(pid: 5101, start: 55)
    _ = wakeEngine.evaluate([daemon], at: reading(0, awake: 0), settings: CoreSettings())
    wakeClock.set(reading(40, awake: 30))
    _ = wakeEngine.evaluate([daemon], at: wakeClock.now(), settings: CoreSettings())
    _ = wakeEngine.evaluate([daemon], at: reading(80, awake: 60), settings: CoreSettings())
    _ = wakeEngine.evaluate([daemon], at: reading(120, awake: 90), settings: CoreSettings())
    #expect(wakeEngine.manualCandidates.isEmpty)
}

@Test func cleanupRecorderBatchWaitsOnceAndRecordsMultipleOutcomes() async throws {
    let gradle = sizedGradle(pid: 4101, start: 100, footprint: 600_000_000)
    let kotlin = ProcessSnapshot(
        id: ProcessIdentity(pid: 4150, startMicros: 200),
        parentPID: 4101,
        executablePath: "/usr/bin/java",
        arguments: [
            "java",
            "-cp", "/opt/kotlin/kotlin-daemon-embeddable-2.1.0.jar",
            "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"
        ],
        cpuTime: .zero,
        diskIOBytes: 0,
        physFootprint: 250_000_000,
        listeningPorts: [55001],
        establishedConnections: 1,
        inboundConnections: 0
    )
    let extraGradle = sizedGradle(pid: 4199, start: 300, footprint: 120_000_000)
    let store = StubHistoryStore()
    let sleepCount = Mutex(0)
    let recorder = CleanupRecorder(
        source: SequenceProcessSource([extraGradle]),
        time: FakeTimeSource(reading(500)),
        history: store,
        sleeper: { _ in sleepCount.withLock { $0 += 1 } }
    )

    let results: [CleanupResult] = [
        .exited(gradle.id, .gradle),
        .exited(kotlin.id, .kotlinDaemon),
        .skipped(extraGradle.id, .gradle, .protected)
    ]
    let entries = await recorder.measureAndRecordBatch(
        results: results,
        beforeSnapshots: [gradle, kotlin, extraGradle],
        settings: CoreSettings(),
        measureDelay: .seconds(10)
    )

    #expect(sleepCount.withLock { $0 } == 1)
    #expect(entries.count == 3)
    #expect(entries[0].reclaimedMemoryBytes == 600_000_000)
    #expect(!entries[0].respawned)
    #expect(entries[1].reclaimedMemoryBytes == 250_000_000)
    #expect(!entries[1].respawned)
    #expect(entries[2].outcome == .skipped)
    #expect(entries[2].skipReasonCode == "protected")
    #expect(entries[2].measurement == nil)
    let stored = try await store.recent(limit: 10)
    #expect(stored.count == 3)
}

@Test func oneRespawnIsChargedToOneEntryOfABatch() async throws {
    let cleaned = (1...3).map { sizedGradle(pid: 4100 + PID($0), start: UInt64($0), footprint: 500_000_000) }
    let newDaemon = sizedGradle(pid: 4999, start: 999, footprint: 150_000_000)
    let recorder = CleanupRecorder(
        source: SequenceProcessSource([newDaemon]), time: FakeTimeSource(reading(500)),
        history: StubHistoryStore(), sleeper: { _ in }
    )
    let entries = await recorder.measureAndRecordBatch(
        results: cleaned.map { .exited($0.id, .gradle) }, beforeSnapshots: cleaned, settings: CoreSettings()
    )
    // The next build started one daemon: one row is respawned, the others keep their full reclaim.
    #expect(entries.map(\.respawned) == [true, false, false])
    #expect(entries.map(\.reclaimedMemoryBytes) == [350_000_000, 500_000_000, 500_000_000])
}

@Test func eachRespawnOfABatchIsChargedToItsOwnEntry() async throws {
    let cleaned = (1...3).map { sizedGradle(pid: 4100 + PID($0), start: UInt64($0), footprint: 500_000_000) }
    let newDaemons = [
        sizedGradle(pid: 4998, start: 998, footprint: 600_000_000),
        sizedGradle(pid: 4999, start: 999, footprint: 150_000_000)
    ]
    let recorder = CleanupRecorder(
        source: SequenceProcessSource(newDaemons), time: FakeTimeSource(reading(500)),
        history: StubHistoryStore(), sleeper: { _ in }
    )
    let entries = await recorder.measureAndRecordBatch(
        results: cleaned.map { .exited($0.id, .gradle) }, beforeSnapshots: cleaned, settings: CoreSettings()
    )
    #expect(entries.map(\.respawned) == [true, true, false])
    #expect(entries.map(\.reclaimedMemoryBytes) == [0, 350_000_000, 500_000_000])
}

@Test func respawnsBeyondTheBatchSizeAreChargedToItsLastEntry() async throws {
    let cleaned = (1...2).map { sizedGradle(pid: 4100 + PID($0), start: UInt64($0), footprint: 500_000_000) }
    let newDaemons = (1...3).map { sizedGradle(pid: 4900 + PID($0), start: 900 + UInt64($0), footprint: 100_000_000) }
    let recorder = CleanupRecorder(
        source: SequenceProcessSource(newDaemons), time: FakeTimeSource(reading(500)),
        history: StubHistoryStore(), sleeper: { _ in }
    )
    let stuck = sizedGradle(pid: 4200, start: 200, footprint: 500_000_000)
    let entries = await recorder.measureAndRecordBatch(
        results: cleaned.map { .exited($0.id, .gradle) } + [.timedOut(stuck.id, .gradle)],
        beforeSnapshots: cleaned + [stuck], settings: CoreSettings()
    )
    // The timed-out entry is last in the batch but never exited, so the last exited entry takes the extra.
    #expect(entries.map(\.respawned) == [true, true, false])
    #expect(entries.map(\.reclaimedMemoryBytes) == [400_000_000, 300_000_000, nil])
}

@Test func recordBatchReportsAFailedWriteButKeepsTheEntries() async {
    struct DiskFull: Error {}
    struct FailingStore: HistoryStore {
        func append(_ entry: CleanupHistoryEntry) async throws { throw DiskFull() }
        func recent(limit: Int) async throws -> [CleanupHistoryEntry] { [] }
    }
    let daemon = sizedGradle(pid: 4101, start: 1, footprint: 1)
    let recorder = CleanupRecorder(
        source: SequenceProcessSource([]), time: FakeTimeSource(reading(500)), history: FailingStore(),
        sleeper: { _ in }
    )
    let recorded = await recorder.recordBatch(
        results: [.skipped(daemon.id, .gradle, .protected)], beforeSnapshots: [daemon], settings: CoreSettings()
    )
    #expect(recorded.entries.count == 1)
    #expect(recorded.writeError is DiskFull)
}

@Test func recordBatchLeavesMeasurementNilWhenPostSleepSnapshotThrowsOrCancelled() async {
    struct ThrowingSource: ProcessSource {
        struct Boom: Error {}
        func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] { throw Boom() }
    }
    let daemon = sizedGradle(pid: 4101, start: 1, footprint: 500_000_000)
    let throwRecorder = CleanupRecorder(
        source: ThrowingSource(), time: FakeTimeSource(reading(500)), history: StubHistoryStore(),
        sleeper: { _ in }
    )
    let throwResult = await throwRecorder.recordBatch(
        results: [.exited(daemon.id, .gradle)], beforeSnapshots: [daemon], settings: CoreSettings()
    )
    #expect(throwResult.entries.count == 1)
    #expect(throwResult.entries[0].measurement == nil)

    let task = Task {
        let cancelRecorder = CleanupRecorder(
            source: SequenceProcessSource([]), time: FakeTimeSource(reading(500)), history: StubHistoryStore(),
            sleeper: { _ in try await Task.sleep(for: .seconds(60)) }
        )
        return await cancelRecorder.recordBatch(
            results: [.exited(daemon.id, .gradle)], beforeSnapshots: [daemon], settings: CoreSettings()
        )
    }
    task.cancel()
    let cancelResult = await task.value
    #expect(cancelResult.entries.count == 1)
    #expect(cancelResult.entries[0].measurement == nil)
}

@Test func historyEntryIDsStayUniqueAndSchemaVersionIsValidated() throws {
    let process = CleanupHistoryProcess(pid: 4101, startMicros: 1, tool: .gradle, beforeMemoryBytes: 100)
    let first = CleanupHistoryEntry(recordedAtEpochSeconds: 500, process: process, outcome: .skipped,
                                    skipReasonCode: "observationStale")
    let second = CleanupHistoryEntry(recordedAtEpochSeconds: 500, process: process, outcome: .skipped,
                                     skipReasonCode: "observationStale")
    #expect(first.id != second.id)

    let legacyJSON = """
    {"schemaVersion":1,"recordedAtEpochSeconds":500,\
    "process":{"pid":4101,"startMicros":1,"tool":"gradle","beforeMemoryBytes":100},\
    "outcome":"skipped","skipReasonCode":"protected"}
    """
    let legacy = try JSONDecoder().decode(CleanupHistoryEntry.self, from: Data(legacyJSON.utf8))
    #expect(legacy.eventID == nil)
    #expect(legacy.id == "500-4101-1-skipped-protected")

    let futureVersionJSON = """
    {"schemaVersion":99,"recordedAtEpochSeconds":500,\
    "process":{"pid":4101,"startMicros":1,"tool":"gradle","beforeMemoryBytes":100},"outcome":"exited"}
    """
    #expect(throws: DecodingError.self) {
        _ = try JSONDecoder().decode(CleanupHistoryEntry.self, from: Data(futureVersionJSON.utf8))
    }
}

@Test func recorderMapsObservationStaleSkipReason() async {
    let daemon = sizedGradle(pid: 4101, start: 1, footprint: 100)
    let recorder = CleanupRecorder(
        source: SequenceProcessSource([]), time: FakeTimeSource(reading(500)), history: StubHistoryStore(),
        sleeper: { _ in }
    )
    let entry = await recorder.measureAndRecord(
        result: .skipped(daemon.id, .gradle, .observationStale), beforeSnapshots: [daemon], settings: CoreSettings()
    )
    #expect(entry.skipReasonCode == "observationStale")
}

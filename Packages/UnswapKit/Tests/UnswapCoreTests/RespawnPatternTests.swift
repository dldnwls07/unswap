import Testing
@testable import UnswapCore

struct RespawnPatternTests {
    private let now = reading(0)
    private var nowSeconds: Int64 { Int64(now.wall / .seconds(1)) }

    private func entry(
        _ respawned: Bool?, ago seconds: Int64, tool: ToolID = .gradle, pid: PID = 1
    ) -> CleanupHistoryEntry {
        CleanupHistoryEntry(
            recordedAtEpochSeconds: nowSeconds - seconds,
            process: CleanupHistoryProcess(pid: pid, startMicros: 1, tool: tool, beforeMemoryBytes: nil),
            outcome: respawned == nil ? .skipped : .exited,
            measurement: respawned.map {
                CleanupHistoryMeasurement(reclaimedMemoryBytes: 0, respawned: $0, measuredAfterSeconds: 10)
            })
    }

    /// One cleanup an hour, newest first.
    private func pattern(_ respawns: [Bool?]) -> RespawnPattern? {
        let history = respawns.enumerated().map { entry($1, ago: Int64($0 + 1) * 3600) }
        return RespawnPattern.find(for: .gradle, in: history, now: now)
    }

    @Test func needsThreeCleanupsAndEightyPercent() {
        #expect(pattern([true, true]) == nil)
        #expect(pattern([true, true, true]) == RespawnPattern(respawns: 3, cleanups: 3))
        #expect(pattern([true, true, true, false]) == nil)
        #expect(pattern([false, true, true, true, true]) == RespawnPattern(respawns: 4, cleanups: 5))
        #expect(pattern([]) == nil)
    }

    @Test func onlyTheLastFiveMeasuredCleanupsCount() {
        #expect(pattern([true, true, true, true, true, false, false, false])?.cleanups == 5)
        #expect(pattern([false, false, true, true, true, true, true]) == nil)
        // Skipped attempts were never measured, so they neither count nor push others out.
        #expect(pattern([nil, nil, true, true, true]) == RespawnPattern(respawns: 3, cleanups: 3))
    }

    @Test func aBatchCountsOnce() {
        let batch = (1...5).map { entry(true, ago: 60, pid: $0) }
        #expect(RespawnPattern.find(for: .gradle, in: batch, now: now) == nil)
        // One respawn makes the whole batch a respawn.
        let mixed = (1...3).flatMap { [entry(true, ago: $0 * 60), entry(false, ago: $0 * 60, pid: 2)] }
        #expect(RespawnPattern.find(for: .gradle, in: mixed, now: now) == RespawnPattern(respawns: 3, cleanups: 3))
    }

    @Test func endsAfterTwoWeeksAndStaysPerTool() {
        let day: Int64 = 24 * 60 * 60
        let history = [13, 13, 13].enumerated().map { entry(true, ago: Int64($1) * day + Int64($0)) }
        #expect(RespawnPattern.find(for: .gradle, in: history, now: now) != nil)
        #expect(RespawnPattern.find(for: .kotlinDaemon, in: history, now: now) == nil)
        #expect(Set(RespawnPattern.all(in: history, now: now).keys) == [.gradle])
        #expect(RespawnPattern.find(for: .gradle, in: history, now: reading(Double(2 * day))) == nil)
    }

    @Test func excludedToolsAreNotOfferedUntilThePatternEnds() throws {
        var engine = Engine()
        var states: [ProcessState] = []
        for minute in 0...61 {
            states = Array(engine.evaluate(
                [gradleDaemon()], at: reading(Double(minute * 60)), settings: CoreSettings()).values)
        }
        try #require(states.contains { $0.isSafe })
        var gate = AutoCleanGate()
        #expect(gate.batch(states: states, enabled: true, allowed: true, excluding: [.gradle]).isEmpty)
        #expect(gate.batch(states: states, enabled: true, allowed: true, excluding: [.kotlinDaemon]).count == 1)
        // Offered already, so a daemon that survived SIGTERM is not signaled again after an exclusion ends.
        #expect(gate.batch(states: states, enabled: true, allowed: true, excluding: [.gradle]).isEmpty)
        #expect(gate.batch(states: states, enabled: true, allowed: true).isEmpty)
    }
}

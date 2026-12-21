import Testing
@testable import UnswapCore

private func run(_ engine: inout Engine, _ daemon: ProcessSnapshot, at time: TimeReading,
                 settings: CoreSettings = CoreSettings()) throws -> ProcessState {
    try #require(engine.evaluate([daemon], at: time, settings: settings)[daemon.id])
}

private struct ConstantSource: ProcessSource {
    let process: ProcessSnapshot
    func snapshot(argvFor selector: ArgvSelector) -> [ProcessSnapshot] { [process] }
}

@Test func sixtyMinutesOfIdleWithFakeTime() async throws {
    let source = ConstantSource(process: gradleDaemon())
    let clock = FakeTimeSource()
    var engine = Engine()
    var state = ProcessState.unknown
    for minute in 0 ... 60 {
        clock.set(reading(Double(minute * 60)))
        state = try #require(try await engine.scan(source, time: clock, settings: CoreSettings()).values.first)
        if minute < 60 { #expect(!state.isSafe, "safe at minute \(minute)") }
    }
    guard case .safeToClean(let candidate) = state else { Issue.record("\(state)"); return }
    #expect(candidate.idleFor == .seconds(3600))
    #expect(candidate.plan == .terminate(grace: .seconds(10), order: 0))
}

@Test func thresholdSettingIsClamped() {
    #expect(CoreSettings(idleThreshold: .seconds(1)).idleThreshold == .seconds(15 * 60))
    #expect(CoreSettings(idleThreshold: .seconds(99_999)).idleThreshold == .seconds(3 * 3600))
}

@Test func engineExposesTheExistingEvidenceForIdleProcesses() throws {
    var engine = Engine()
    let daemon = gradleDaemon()
    for seconds in stride(from: 0.0, to: 120, by: 30) {
        _ = try run(&engine, daemon, at: reading(seconds))
    }
    #expect(try run(&engine, daemon, at: reading(120)) == .idle(idleFor: .seconds(120), candidate: true))
    let evidence = engine.latestEvidence[daemon.id]
    #expect(evidence == engine.manualCandidates[daemon.id]?.evidence)
    #expect(evidence?.contains { $0.code == .clientConnections && $0.pointsToIdle } == true)
    #expect(evidence?.contains { $0.code == .workerChildren && $0.pointsToIdle } == true)
    engine.resetActivity()
    #expect(engine.latestEvidence.isEmpty)
    #expect(engine.latestJudgments.isEmpty)
}

@Test func sleepRestartsIdleTimeAndHoldsManualCleanupAfterWake() throws {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 600, by: 30) { _ = try run(&engine, daemon, at: reading(sec)) }
    #expect(try run(&engine, daemon, at: reading(630)) == .idle(idleFor: .seconds(630), candidate: true))
    // Sleep for two hours: continuous jumps, suspending barely moves.
    let wake = 630.0 + 7200
    var awake = 660.0, cont = wake
    #expect(try run(&engine, daemon, at: reading(cont, awake: awake)) == .observing)
    while cont < wake + 3570 {
        cont += 30; awake += 30
        let state = try run(&engine, daemon, at: reading(cont, awake: awake))
        let sinceWake = cont - wake
        // Neither the 2h of sleep nor the 10 idle minutes before it count: idle restarts at wake.
        if sinceWake >= 90 {
            #expect(state == .idle(idleFor: .seconds(sinceWake), candidate: true), "at +\(sinceWake)s: \(state)")
            let expectedVerdict: ProcessJudgment.Verdict = sinceWake < 300 ? .idleWakeHold : .idleBelowThreshold
            #expect(engine.latestJudgments[daemon.id]?.verdict == expectedVerdict)
        }
        #expect((engine.manualCandidates[daemon.id] != nil) == (sinceWake >= 300), "manual at +\(sinceWake)s")
    }
    cont += 30; awake += 30
    #expect(try run(&engine, daemon, at: reading(cont, awake: awake)).isSafe)
    #expect(engine.latestJudgments[daemon.id] == ProcessJudgment(verdict: .safeToClean))
}

@Test func gapsDoNotCountAsQuiet() throws {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 4000, by: 200) {
        #expect(try run(&engine, daemon, at: reading(sec)) == .observing)
    }
}

@Test func unobservedGapAfterQuietWindowRestartsIdleTime() throws {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 3300, by: 30) {
        _ = try run(&engine, daemon, at: reading(sec))
    }
    #expect(try run(&engine, daemon, at: reading(3330)) == .idle(idleFor: .seconds(3330), candidate: true))
    // Ten-minute App Nap gap without sleep (continuous and suspending advance equally by 600s > maxGap).
    #expect(try run(&engine, daemon, at: reading(3930)) == .observing)
    #expect(engine.latestJudgments[daemon.id] == ProcessJudgment(verdict: .observing))
    for sec in stride(from: 3960.0, through: 4020, by: 30) {
        _ = try run(&engine, daemon, at: reading(sec))
    }
    #expect(try run(&engine, daemon, at: reading(4050)) == .idle(idleFor: .seconds(120), candidate: true))
    #expect(engine.latestJudgments[daemon.id] == ProcessJudgment(verdict: .idleBelowThreshold, thresholdMinutes: 60))
}

@Test func activityInsideAGapCounts() throws {
    var engine = Engine()
    for sec in stride(from: 0.0, through: 120, by: 30) { _ = try run(&engine, gradleDaemon(), at: reading(sec)) }
    // 10 CPU-minutes over a 30-minute gap: active even though the gap is not quiet time.
    let busy = gradleDaemon(cpu: .seconds(600))
    guard case .active(let evidence) = try run(&engine, busy, at: reading(1920)) else {
        Issue.record("not active"); return
    }
    #expect(evidence.map(\.code) == [.cpuRate])
    #expect(engine.latestJudgments[busy.id] == ProcessJudgment(verdict: .active))
    // Idle time restarts from that activity.
    for sec in stride(from: 1950.0, through: 2040, by: 30) { _ = try run(&engine, busy, at: reading(sec)) }
    #expect(try run(&engine, busy, at: reading(2070)) == .idle(idleFor: .seconds(150), candidate: true))
}

@Test func diskRateUsesAwakeTime() throws {
    var tracker = ActivityTracker()
    tracker.advance(to: reading(0))
    _ = tracker.record(gradleDaemon(), evidence: [])
    tracker.advance(to: reading(60))
    let disk = try #require(
        tracker.rateEvidence(for: gradleDaemon(ioBytes: 3 * 1024 * 1024))
            .first { $0.code == .diskIORate }
    )
    #expect(disk.value == Double(3 * 1024 * 1024))
    #expect(!disk.pointsToIdle)
}

@Test func pidReuseIsANewIdentity() throws {
    var engine = Engine()
    for sec in stride(from: 0.0, through: 120, by: 30) {
        _ = try run(&engine, gradleDaemon(start: 1), at: reading(sec))
    }
    #expect(try run(&engine, gradleDaemon(start: 1), at: reading(150)).isIdleOrSafe)
    let reused = gradleDaemon(start: 2)
    let states = engine.evaluate([reused], at: reading(180), settings: CoreSettings())
    #expect(states == [reused.id: .observing])
}

@Test func protectedIdentityBeatsIdle() throws {
    var engine = Engine()
    let daemon = gradleDaemon()
    let settings = CoreSettings(idleThreshold: .seconds(15 * 60), protectedIdentities: [daemon.id])
    for sec in stride(from: 0.0, through: 3600, by: 30) {
        #expect(try run(&engine, daemon, at: reading(sec), settings: settings) == .protected)
        #expect(engine.latestJudgments[daemon.id] == ProcessJudgment(verdict: .protected))
    }
}

@Test func resetActivityRestartsObservationAfterPause() throws {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 3600, by: 30) { _ = try run(&engine, daemon, at: reading(sec)) }
    #expect(try run(&engine, daemon, at: reading(3630)).isSafe)
    #expect(!engine.manualCandidates.isEmpty)
    // Paused for 30 minutes, then resumed: the unobserved gap must not keep the daemon safe.
    engine.resetActivity()
    #expect(engine.manualCandidates.isEmpty)
    #expect(try run(&engine, daemon, at: reading(5430)) == .observing)
    #expect(try run(&engine, daemon, at: reading(5460)) == .observing)
}

@Test func engineLatestJudgmentsCoverDetectOnlyAndUnsupportedStates() throws {
    let nodeIdle = ProcessSnapshot(
        id: ProcessIdentity(pid: 5100, startMicros: 1), parentPID: 1, executablePath: "/usr/local/bin/node",
        arguments: ["node", "script.js"], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [], establishedConnections: 0
    )
    let nodeServer = ProcessSnapshot(
        id: ProcessIdentity(pid: 5101, startMicros: 1), parentPID: 1, executablePath: "/usr/local/bin/node",
        arguments: ["node", "server.js"], cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [3000], establishedConnections: 0
    )
    let nodeActive = ProcessSnapshot(
        id: ProcessIdentity(pid: 5101, startMicros: 1), parentPID: 1, executablePath: "/usr/local/bin/node",
        arguments: ["node", "server.js"], cpuTime: .seconds(5), diskIOBytes: 0, physFootprint: 0,
        listeningPorts: [3000], establishedConnections: 0
    )
    let gradle10 = gradleDaemon(pid: 5102, start: 1, version: "10.0")
    var engine = Engine()
    for sec in stride(from: 0.0, through: 90, by: 30) {
        _ = engine.evaluate([nodeIdle, nodeServer, gradle10], at: reading(sec), settings: CoreSettings())
    }
    _ = engine.evaluate([nodeIdle, nodeActive, gradle10], at: reading(120), settings: CoreSettings())
    #expect(engine.latestJudgments[nodeIdle.id] == ProcessJudgment(verdict: .detectOnlyIdle))
    #expect(engine.latestJudgments[nodeActive.id] == ProcessJudgment(verdict: .detectOnlyActive))
    #expect(engine.latestJudgments[gradle10.id] == ProcessJudgment(verdict: .unsupportedVersion))
}

@Test func engineExposesWhatItJudgedAndSkipsDisabledRules() {
    let daemon = gradleDaemon()
    var engine = Engine()
    _ = engine.evaluate([daemon], at: reading(0), settings: CoreSettings())
    #expect(engine.latestMatches[daemon.id]?.match.tool == .gradle)
    #expect(engine.latestMatches[daemon.id]?.support == GradleRule().support)

    _ = engine.evaluate([daemon], at: reading(3), settings: CoreSettings(disabledRules: [.gradle]))
    #expect(engine.latestMatches[daemon.id] == nil)
    engine.resetActivity()
    #expect(engine.latestMatches.isEmpty)
}

@Test func idleMinutesRangeMatchesTheThresholdRange() {
    #expect(IdlePolicy.idleMinutesRange == 15...180)
    #expect(IdlePolicy.clampedIdleMinutes(1) == 15)
    #expect(IdlePolicy.clampedIdleMinutes(90) == 90)
    #expect(IdlePolicy.clampedIdleMinutes(999) == 180)
}

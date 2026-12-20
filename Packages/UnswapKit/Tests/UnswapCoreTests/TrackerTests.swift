import Testing
@testable import UnswapCore

private func run(_ engine: inout Engine, _ daemon: ProcessSnapshot, at time: TimeReading,
                 settings: CoreSettings = CoreSettings()) -> ProcessState {
    engine.evaluate([daemon], at: time, settings: settings)[daemon.id]!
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
        state = try await engine.scan(source, time: clock, settings: CoreSettings()).values.first!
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

@Test func engineExposesTheExistingEvidenceForIdleProcesses() {
    var engine = Engine()
    let daemon = gradleDaemon()
    for seconds in stride(from: 0.0, to: 120, by: 30) {
        _ = run(&engine, daemon, at: reading(seconds))
    }
    #expect(run(&engine, daemon, at: reading(120)) == .idle(idleFor: .seconds(120), candidate: true))
    let evidence = engine.latestEvidence[daemon.id]
    #expect(evidence == engine.manualCandidates[daemon.id]?.evidence)
    #expect(evidence?.contains { $0.code == .clientConnections && $0.pointsToIdle } == true)
    #expect(evidence?.contains { $0.code == .workerChildren && $0.pointsToIdle } == true)
    engine.resetActivity()
    #expect(engine.latestEvidence.isEmpty)
}

@Test func sleepRestartsIdleTimeAndHoldsManualCleanupAfterWake() {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 600, by: 30) { _ = run(&engine, daemon, at: reading(sec)) }
    #expect(run(&engine, daemon, at: reading(630)) == .idle(idleFor: .seconds(630), candidate: true))
    // Sleep for two hours: continuous jumps, suspending barely moves.
    let wake = 630.0 + 7200
    var awake = 660.0, cont = wake
    #expect(run(&engine, daemon, at: reading(cont, awake: awake)) == .observing)
    while cont < wake + 3570 {
        cont += 30; awake += 30
        let state = run(&engine, daemon, at: reading(cont, awake: awake))
        let sinceWake = cont - wake
        // Neither the 2h of sleep nor the 10 idle minutes before it count: idle restarts at wake.
        if sinceWake >= 90 {
            #expect(state == .idle(idleFor: .seconds(sinceWake), candidate: true), "at +\(sinceWake)s: \(state)")
        }
        #expect((engine.manualCandidates[daemon.id] != nil) == (sinceWake >= 300), "manual at +\(sinceWake)s")
    }
    cont += 30; awake += 30
    #expect(run(&engine, daemon, at: reading(cont, awake: awake)).isSafe)
}

@Test func gapsDoNotCountAsQuiet() {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 4000, by: 200) {
        #expect(run(&engine, daemon, at: reading(sec)) == .observing)
    }
}

@Test func activityInsideAGapCounts() {
    var engine = Engine()
    for sec in stride(from: 0.0, through: 120, by: 30) { _ = run(&engine, gradleDaemon(), at: reading(sec)) }
    // 10 CPU-minutes over a 30-minute gap: active even though the gap is not quiet time.
    let busy = gradleDaemon(cpu: .seconds(600))
    guard case .active(let evidence) = run(&engine, busy, at: reading(1920)) else { Issue.record("not active"); return }
    #expect(evidence.map(\.code) == [.cpuRate])
    // Idle time restarts from that activity.
    for sec in stride(from: 1950.0, through: 2040, by: 30) { _ = run(&engine, busy, at: reading(sec)) }
    #expect(run(&engine, busy, at: reading(2070)) == .idle(idleFor: .seconds(150), candidate: true))
}

@Test func diskRateUsesAwakeTime() {
    var tracker = ActivityTracker()
    tracker.advance(to: reading(0))
    _ = tracker.record(gradleDaemon(), evidence: [])
    tracker.advance(to: reading(60))
    let disk = tracker.rateEvidence(for: gradleDaemon(ioBytes: 3 * 1024 * 1024)).first { $0.code == .diskIORate }!
    #expect(disk.value == Double(3 * 1024 * 1024))
    #expect(!disk.pointsToIdle)
}

@Test func pidReuseIsANewIdentity() {
    var engine = Engine()
    for sec in stride(from: 0.0, through: 120, by: 30) { _ = run(&engine, gradleDaemon(start: 1), at: reading(sec)) }
    #expect(run(&engine, gradleDaemon(start: 1), at: reading(150)).isIdleOrSafe)
    let reused = gradleDaemon(start: 2)
    let states = engine.evaluate([reused], at: reading(180), settings: CoreSettings())
    #expect(states == [reused.id: .observing])
}

@Test func protectedIdentityBeatsIdle() {
    var engine = Engine()
    let daemon = gradleDaemon()
    let settings = CoreSettings(idleThreshold: .seconds(15 * 60), protectedIdentities: [daemon.id])
    for sec in stride(from: 0.0, through: 3600, by: 30) {
        #expect(run(&engine, daemon, at: reading(sec), settings: settings) == .protected)
    }
}

@Test func resetActivityRestartsObservationAfterPause() {
    var engine = Engine()
    let daemon = gradleDaemon()
    for sec in stride(from: 0.0, through: 3600, by: 30) { _ = run(&engine, daemon, at: reading(sec)) }
    #expect(run(&engine, daemon, at: reading(3630)).isSafe)
    #expect(!engine.manualCandidates.isEmpty)
    // Paused for 30 minutes, then resumed: the unobserved gap must not keep the daemon safe.
    engine.resetActivity()
    #expect(engine.manualCandidates.isEmpty)
    #expect(run(&engine, daemon, at: reading(5430)) == .observing)
    #expect(run(&engine, daemon, at: reading(5460)) == .observing)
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

import Testing
@testable import UnswapCore

private func run(_ engine: inout Engine, _ p: ProcessSnapshot, at r: TimeReading,
                 settings: CoreSettings = CoreSettings()) -> ProcessState {
    engine.evaluate([p], at: r, settings: settings)[p.id]!
}

private struct ConstantSource: ProcessSource {
    let process: ProcessSnapshot
    func snapshot(argvFor executableNames: Set<String>) -> [ProcessSnapshot] { [process] }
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
    guard case .safeToClean(let c) = state else { Issue.record("\(state)"); return }
    #expect(c.idleFor == .seconds(3600))
    #expect(c.plan == .terminate(grace: .seconds(10), order: 0))
}

@Test func thresholdSettingIsClamped() {
    #expect(CoreSettings(idleThreshold: .seconds(1)).idleThreshold == .seconds(15 * 60))
    #expect(CoreSettings(idleThreshold: .seconds(99_999)).idleThreshold == .seconds(3 * 3600))
}

@Test func wakeHoldsSafeForFiveMinutes() {
    var engine = Engine()
    let p = gradleDaemon()
    for t in stride(from: 0.0, through: 600, by: 30) { _ = run(&engine, p, at: reading(t)) }
    // Sleep for two hours: continuous jumps, suspending barely moves.
    var awake = 630.0, cont = 600.0 + 7200
    let held = run(&engine, p, at: reading(cont, awake: awake))
    #expect(held == .observing || held.isIdleOrSafe)
    #expect(!held.isSafe)
    while cont < 7800 + 300 {
        cont += 30; awake += 30
        let s = run(&engine, p, at: reading(cont, awake: awake))
        #expect(cont - 7800 >= 300 ? s.isSafe : !s.isSafe, "at +\(cont - 7800)s after wake: \(s)")
    }
}

@Test func gapsDoNotCountAsQuiet() {
    var engine = Engine()
    let p = gradleDaemon()
    for t in stride(from: 0.0, through: 4000, by: 200) {
        #expect(run(&engine, p, at: reading(t)) == .observing)
    }
}

@Test func activityInsideAGapCounts() {
    var engine = Engine()
    for t in stride(from: 0.0, through: 120, by: 30) { _ = run(&engine, gradleDaemon(), at: reading(t)) }
    // 10 CPU-minutes over a 30-minute gap: active even though the gap is not quiet time.
    let busy = gradleDaemon(cpu: .seconds(600))
    guard case .active(let ev) = run(&engine, busy, at: reading(1920)) else { Issue.record("not active"); return }
    #expect(ev.map(\.code) == [.cpuRate])
    // Idle time restarts from that activity.
    for t in stride(from: 1950.0, through: 2040, by: 30) { _ = run(&engine, busy, at: reading(t)) }
    #expect(run(&engine, busy, at: reading(2070)) == .idle(idleFor: .seconds(150), candidate: true))
}

@Test func diskRateUsesAwakeTime() {
    var tracker = ActivityTracker()
    tracker.advance(to: reading(0))
    _ = tracker.record(gradleDaemon(), evidence: [])
    tracker.advance(to: reading(60))
    let disk = tracker.rateEvidence(for: gradleDaemon(io: 3 * 1024 * 1024)).first { $0.code == .diskIORate }!
    #expect(disk.value == Double(3 * 1024 * 1024))
    #expect(!disk.pointsToIdle)
}

@Test func pidReuseIsANewIdentity() {
    var engine = Engine()
    for t in stride(from: 0.0, through: 120, by: 30) { _ = run(&engine, gradleDaemon(start: 1), at: reading(t)) }
    #expect(run(&engine, gradleDaemon(start: 1), at: reading(150)).isIdleOrSafe)
    let reused = gradleDaemon(start: 2)
    let states = engine.evaluate([reused], at: reading(180), settings: CoreSettings())
    #expect(states == [reused.id: .observing])
}

@Test func protectedIdentityBeatsIdle() {
    var engine = Engine()
    let p = gradleDaemon()
    let settings = CoreSettings(idleThreshold: .seconds(15 * 60), protectedIdentities: [p.id])
    for t in stride(from: 0.0, through: 3600, by: 30) {
        #expect(run(&engine, p, at: reading(t), settings: settings) == .protected)
    }
}

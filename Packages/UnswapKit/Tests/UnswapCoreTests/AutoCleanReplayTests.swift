import Testing
@testable import UnswapCore

/// The same call the App makes after each scan, with auto-clean on and cleanup allowed.
private func offers(_ steps: [[PID: ProcessState]]) -> [Bool] {
    var gate = AutoCleanGate()
    return steps.map { !gate.batch(states: $0.values, enabled: true, allowed: true).isEmpty }
}

@Test func idleGradleFixtureTriggersAutoCleanExactlyOnce() async throws {
    let steps = try await replay("gradle-idle")
    // Replaying the final scan again is a daemon that survived SIGTERM: it stays ready but must not be re-offered.
    let last = try #require(steps.last)
    let result = offers(steps + [last, last])
    #expect(result == Array(repeating: false, count: steps.count - 1) + [true, false, false])
}

@Test(arguments: [
    "gradle-building", "kotlin-with-active-gradle", "gradle-10", "mcp-orphan", "dev-server-orphan", "node-server",
    "unknown-java"
])
func fixturesThatAreNotSafeNeverTriggerAutoClean(_ name: String) async throws {
    #expect(offers(try await replay(name)).allSatisfy { !$0 }, "\(name)")
}

@Test func protectedToolNeverTriggersAutoClean() async throws {
    let settings = CoreSettings(protectedTools: [.gradle])
    #expect(offers(try await replay("gradle-idle", settings: settings)).allSatisfy { !$0 })
}

@Test func autoCleanBatchIsEmptyWhenOffOrNotAllowedAndNeverTakesDetectOnly() async throws {
    let steps = try await replay("gradle-idle")
    let ready = try #require(steps.last).values
    var gate = AutoCleanGate()
    #expect(gate.batch(states: ready, enabled: false, allowed: true).isEmpty)
    #expect(gate.batch(states: ready, enabled: true, allowed: false).isEmpty)
    // Declining does not use up the offer: the first allowed poll still gets the daemon.
    #expect(gate.batch(states: ready, enabled: true, allowed: true).count == 1)
    #expect(gate.batch(states: ready, enabled: true, allowed: true).isEmpty)
    // Detect-only states (idle, observing, protected) never enter a batch.
    #expect(gate.batch(states: [.observing, .protected, .idle(idleFor: .seconds(9999), candidate: false)],
                       enabled: true, allowed: true).isEmpty)
}

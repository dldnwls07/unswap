import Testing
@testable import UnswapCore

/// What the App feeds the gate after each scan: the identities that are Safe to Clean right now.
private func readyIdentities(_ states: [PID: ProcessState]) -> [ProcessIdentity] {
    states.values.compactMap { state in
        if case .safeToClean(let candidate) = state { candidate.identity } else { nil }
    }
}

private func offers(_ steps: [[PID: ProcessState]]) -> [Bool] {
    var gate = AutoCleanGate()
    return steps.map { !gate.freshIdentities(ready: readyIdentities($0)).isEmpty }
}

@Test func idleGradleFixtureTriggersAutoCleanExactlyOnce() async throws {
    let steps = try await replay("gradle-idle")
    // Replaying the final scan again is a daemon that survived SIGTERM: it stays ready but must not be re-offered.
    let result = offers(steps + [steps.last!, steps.last!])
    #expect(result == [false, false, false, false, false, true, false, false])
}

@Test(arguments: [
    "gradle-building", "kotlin-with-active-gradle", "gradle-10", "mcp-orphan", "node-server", "unknown-java"
])
func fixturesThatAreNotSafeNeverTriggerAutoClean(_ name: String) async throws {
    #expect(offers(try await replay(name)).allSatisfy { !$0 }, "\(name)")
}

@Test func protectedToolNeverTriggersAutoClean() async throws {
    let settings = CoreSettings(protectedTools: [.gradle])
    #expect(offers(try await replay("gradle-idle", settings: settings)).allSatisfy { !$0 })
}

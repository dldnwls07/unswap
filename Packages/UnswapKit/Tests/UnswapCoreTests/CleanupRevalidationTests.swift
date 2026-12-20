import Testing
@testable import UnswapCore

@Test func protectingAToolDuringABatchSparesTheRestOfTheBatch() async throws {
    let gradle = gradleDaemon(pid: 4101, start: 1)
    let kotlin = kotlinDaemon(pid: 4150, start: 2)
    let gradleCandidate = try #require(makeSafeCandidate(for: gradle))
    let kotlinCandidate = try #require(makeSafeCandidate(for: kotlin))
    let settings = MutableSettings()
    // The user protects Kotlin while Gradle is still inside its SIGTERM grace.
    let terminator = SpyTerminator { target, _ in
        if target.tool == .gradle { settings.set(CoreSettings(protectedTools: [.kotlinDaemon])) }
        return .exited
    }
    let results = await CleanupExecutor(
        source: MutableProcessSource([gradle, kotlin]), terminator: terminator,
        time: FakeTimeSource(reading(3700)), ownPID: 9999
    ).executeBatchQuiet([kotlinCandidate, gradleCandidate], settings: settings)
    #expect(results == [.exited(gradle.id, .gradle), .skipped(kotlin.id, .kotlinDaemon, .protected)])
    #expect(terminator.calls.map(\.target.tool) == [.gradle])
}

@Test func missingBaselineIsNotProofOfQuiet() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()
    let executor = CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator, time: FakeTimeSource(reading(3700)),
        ownPID: 9999
    )
    let result = await executor.execute(
        candidate, baselines: [:], baselineTime: reading(3640), settings: CoreSettings()
    )
    guard case .skipped(_, _, .becameActive) = result else {
        Issue.record("expected becameActive, got \(result)")
        return
    }
    #expect(terminator.calls.isEmpty)
}

@Test func noAwakeTimeSinceTheBaselineIsNotProofOfQuiet() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()
    // A sleeper that returns at once (as a cancelled wait does) leaves no awake time to measure.
    let executor = CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator, time: FakeTimeSource(reading(3700)),
        ownPID: 9999, sleeper: { _ in }
    )
    let result = await executor.execute(
        candidate, baselines: [daemon.id: daemon], baselineTime: reading(3700), settings: CoreSettings()
    )
    guard case .skipped(_, _, .becameActive) = result else {
        Issue.record("expected becameActive, got \(result)")
        return
    }
    #expect(terminator.calls.isEmpty)
}

@Test func reusedPIDWithNewStartTimeIsNeverSignaled() async throws {
    let daemon = gradleDaemon(pid: 4101, start: 1)
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()
    let executor = CleanupExecutor(
        source: MutableProcessSource([gradleDaemon(pid: 4101, start: 2)]), terminator: terminator,
        time: FakeTimeSource(reading(3700)), ownPID: 9999
    )
    #expect(await executor.executeQuiet(candidate, settings: CoreSettings())
        == .skipped(daemon.id, .gradle, .processExited))
    #expect(terminator.calls.isEmpty)
}

@Test func batchSignalsADuplicatedCandidateOnce() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()
    let executor = CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator, time: FakeTimeSource(reading(3700)),
        ownPID: 9999
    )
    let results = await executor.executeBatchQuiet([candidate, candidate], settings: CoreSettings())
    #expect(results == [.exited(daemon.id, .gradle)])
    #expect(terminator.calls.count == 1)
}

extension CleanupExecutor {
    /// Revalidates against a one-minute-old baseline equal to the live processes: no new CPU or disk use.
    func executeQuiet(_ candidate: SafeCandidate, settings: some SettingsSource) async -> CleanupResult {
        let (baselines, baselineTime) = await quietBaseline()
        return await execute(candidate, baselines: baselines, baselineTime: baselineTime, settings: settings)
    }

    func executeBatchQuiet(_ candidates: [SafeCandidate], settings: some SettingsSource) async -> [CleanupResult] {
        let (baselines, baselineTime) = await quietBaseline()
        return await executeBatch(candidates, baselines: baselines, baselineTime: baselineTime, settings: settings)
    }

    private func quietBaseline() async -> ([ProcessIdentity: ProcessSnapshot], TimeReading) {
        let live = (try? await source.snapshot(argvFor: registry.argvSelector)) ?? []
        let now = time.now()
        return (Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
                reading(now.continuous / .seconds(1) - 60, awake: now.suspending / .seconds(1) - 60))
    }
}

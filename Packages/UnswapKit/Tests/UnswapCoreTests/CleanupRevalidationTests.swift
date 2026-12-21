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
        candidate, since: ScanObservation(snapshots: [], time: reading(3640)), settings: CoreSettings()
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
        candidate, since: ScanObservation(snapshots: [daemon], time: reading(3700)), settings: CoreSettings()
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

@Test func sleepOrStaleGapDuringRevalidationSkipsAsObservationStale() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()
    let executor = CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator,
        time: FakeTimeSource(reading(3710, awake: 3703)), ownPID: 9999
    )
    let slept = await executor.execute(
        candidate,
        since: ScanObservation(snapshots: [daemon], time: reading(3700, awake: 3700)),
        settings: CoreSettings()
    )
    #expect(slept == .skipped(daemon.id, .gradle, .observationStale))

    let staleExecutor = CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator,
        time: FakeTimeSource(reading(3821, awake: 3821)), ownPID: 9999
    )
    let stale = await staleExecutor.execute(
        candidate,
        since: ScanObservation(snapshots: [daemon], time: reading(3700, awake: 3700)),
        settings: CoreSettings()
    )
    #expect(stale == .skipped(daemon.id, .gradle, .observationStale))
    #expect(terminator.calls.isEmpty)
}

@Test func newlySpawnedUnbaselinedGradleBlocksKotlinRevalidation() async throws {
    let kotlin = kotlinDaemon(pid: 4150, start: 2)
    let kotlinCandidate = try #require(makeSafeCandidate(for: kotlin))
    let newGradle = gradleDaemon(pid: 4200, start: 99)
    let terminator = SpyTerminator()
    let executor = CleanupExecutor(
        source: MutableProcessSource([kotlin, newGradle]), terminator: terminator,
        time: FakeTimeSource(reading(3760)), ownPID: 9999
    )
    let result = await executor.execute(
        kotlinCandidate,
        since: ScanObservation(snapshots: [kotlin], time: reading(3700)),
        settings: CoreSettings()
    )
    guard case .skipped(_, .kotlinDaemon, .becameActive(let evidence)) = result else {
        Issue.record("expected Kotlin skipped due to unbaselined Gradle, got \(result)")
        return
    }
    #expect(evidence.contains { $0.code == .relatedToolActive })
    #expect(terminator.calls.isEmpty)
}

@Test func cancellationDuringRateWindowAndDiskIOSpikeBlockCleanup() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()

    let cancelExecutor = CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator,
        time: FakeTimeSource(reading(3700)), ownPID: 9999,
        sleeper: { _ in throw CancellationError() }
    )
    let cancelled = await cancelExecutor.execute(
        candidate,
        since: ScanObservation(snapshots: [daemon], time: reading(3700)),
        settings: CoreSettings()
    )
    #expect(cancelled == .failed(daemon.id, .gradle, "cancelled"))

    let ioSpike = gradleDaemon(ioBytes: 3 * 1024 * 1024)
    let ioExecutor = CleanupExecutor(
        source: MutableProcessSource([ioSpike]), terminator: terminator,
        time: FakeTimeSource(reading(3760)), ownPID: 9999
    )
    let ioResult = await ioExecutor.execute(
        candidate,
        since: ScanObservation(snapshots: [daemon], time: reading(3700)),
        settings: CoreSettings()
    )
    guard case .skipped(_, .gradle, .becameActive(let evidence)) = ioResult else {
        Issue.record("expected disk I/O spike to skip cleanup, got \(ioResult)")
        return
    }
    #expect(evidence.contains { $0.code == .diskIORate })
    #expect(terminator.calls.isEmpty)
}

extension CleanupExecutor {
    /// Revalidates against a one-minute-old baseline equal to the live processes: no new CPU or disk use.
    func executeQuiet(_ candidate: SafeCandidate, settings: some SettingsSource) async -> CleanupResult {
        await execute(candidate, since: await quietObservation(), settings: settings)
    }

    func executeBatchQuiet(_ candidates: [SafeCandidate], settings: some SettingsSource) async -> [CleanupResult] {
        await executeBatch(candidates, since: await quietObservation(), settings: settings)
    }

    private func quietObservation() async -> ScanObservation {
        let live = (try? await source.snapshot(argvFor: registry.argvSelector)) ?? []
        let now = time.now()
        return ScanObservation(
            snapshots: live, time: reading(now.continuous / .seconds(1) - 60, awake: now.suspending / .seconds(1) - 60)
        )
    }
}

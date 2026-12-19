import Synchronization
import Testing
@testable import UnswapCore

private final class MutableProcessSource: ProcessSource, Sendable {
    private let snapshots: Mutex<[ProcessSnapshot]>

    init(_ snapshots: [ProcessSnapshot]) {
        self.snapshots = Mutex(snapshots)
    }

    func set(_ newSnapshots: [ProcessSnapshot]) {
        snapshots.withLock { $0 = newSnapshots }
    }

    func snapshot(argvFor executableNames: Set<String>) async throws -> [ProcessSnapshot] {
        snapshots.withLock { $0 }
    }
}

private final class SpyTerminator: ProcessTerminator, Sendable {
    struct Call: Sendable {
        let target: RevalidatedTarget
        let grace: Duration
    }

    private let callsStorage = Mutex<[Call]>([])
    private let handler: @Sendable (RevalidatedTarget, Duration) async -> TerminationOutcome

    init(handler: @escaping @Sendable (RevalidatedTarget, Duration) async -> TerminationOutcome = { _, _ in .exited }) {
        self.handler = handler
    }

    var calls: [Call] { callsStorage.withLock { $0 } }

    func terminate(_ target: RevalidatedTarget, grace: Duration) async -> TerminationOutcome {
        callsStorage.withLock { $0.append(Call(target: target, grace: grace)) }
        return await handler(target, grace)
    }
}

private func kotlinDaemon(
    pid: PID = 4150,
    start: UInt64 = 10,
    parentPID: PID = 1,
    version: String = "2.1.0",
    inbound: Int = 0
) -> ProcessSnapshot {
    ProcessSnapshot(
        id: ProcessIdentity(pid: pid, startMicros: start),
        parentPID: parentPID,
        executablePath: "/usr/bin/java",
        arguments: [
            "java",
            "-cp", "/opt/kotlin/kotlin-daemon-embeddable-\(version).jar",
            "org.jetbrains.kotlin.daemon.KotlinCompileDaemon"
        ],
        cpuTime: .zero,
        diskIOBytes: 0,
        physFootprint: 100_000_000,
        listeningPorts: [55001],
        establishedConnections: 1,
        inboundConnections: inbound
    )
}

private func makeSafeCandidate(
    for snapshot: ProcessSnapshot,
    settings: CoreSettings = CoreSettings()
) -> SafeCandidate? {
    var engine = Engine()
    var state: ProcessState = .unknown
    for minute in stride(from: 0, through: 60, by: 1) {
        let readingTime = reading(Double(minute * 60))
        state = engine.evaluate([snapshot], at: readingTime, settings: settings)[snapshot.id] ?? .unknown
    }
    guard case .safeToClean(let candidate) = state else { return nil }
    return candidate
}

@Test func validSafeCandidateRevalidatesAndTerminates() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let source = MutableProcessSource([daemon])
    let terminator = SpyTerminator()
    let clock = FakeTimeSource(reading(3700))

    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)
    let result = await executor.execute(candidate, settings: CoreSettings())

    #expect(result == .exited(daemon.id, .gradle))
    #expect(terminator.calls.count == 1)
    #expect(terminator.calls.first?.target.identity == daemon.id)
    #expect(terminator.calls.first?.target.executablePath == daemon.executablePath)
    #expect(terminator.calls.first?.grace == .seconds(10))
}

@Test func rejectsSystemAndSelfPIDs() async throws {
    let daemon = gradleDaemon()
    let validCandidate = try #require(makeSafeCandidate(for: daemon))
    let source = MutableProcessSource([daemon])
    let clock = FakeTimeSource(reading(3700))

    let systemDaemon = ProcessSnapshot(
        id: ProcessIdentity(pid: 1, startMicros: 1),
        parentPID: 0,
        executablePath: "/usr/bin/java",
        arguments: ["java", "-Xmx512m", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.10.2"],
        cpuTime: .zero,
        diskIOBytes: 0,
        physFootprint: 0,
        listeningPorts: [54123],
        establishedConnections: 18,
        inboundConnections: 0
    )
    let pidOne = try #require(makeSafeCandidate(for: systemDaemon))
    let terminator = SpyTerminator()
    let pidOneExecutor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)
    let systemResult = await pidOneExecutor.execute(pidOne, settings: CoreSettings())
    #expect(systemResult == .skipped(pidOne.identity, .gradle, .systemProcess))

    let selfExecutor = CleanupExecutor(
        source: source, terminator: terminator, time: clock, ownPID: validCandidate.identity.pid
    )
    let selfResult = await selfExecutor.execute(validCandidate, settings: CoreSettings())
    #expect(selfResult == .skipped(validCandidate.identity, .gradle, .selfProcess))
    #expect(terminator.calls.isEmpty)
}

@Test func rejectsProtectedToolsAndIdentities() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let source = MutableProcessSource([daemon])
    let terminator = SpyTerminator()
    let clock = FakeTimeSource(reading(3700))
    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)

    let protectedTool = CoreSettings(protectedTools: [.gradle])
    #expect(await executor.execute(candidate, settings: protectedTool) == .skipped(daemon.id, .gradle, .protected))

    let protectedIdentity = CoreSettings(protectedIdentities: [daemon.id])
    #expect(await executor.execute(candidate, settings: protectedIdentity) == .skipped(daemon.id, .gradle, .protected))
    #expect(terminator.calls.isEmpty)
}

@Test func rejectsMissingProcess() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let source = MutableProcessSource([])
    let terminator = SpyTerminator()
    let clock = FakeTimeSource(reading(3700))
    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)

    #expect(await executor.execute(candidate, settings: CoreSettings()) == .skipped(daemon.id, .gradle, .processExited))
    #expect(terminator.calls.isEmpty)
}

@Test func rejectsExecSwapEvenWithMatchingIdentity() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let swapped = ProcessSnapshot(
        id: daemon.id,
        parentPID: daemon.parentPID,
        executablePath: "/Library/Java/Other/bin/java",
        arguments: daemon.arguments,
        cpuTime: daemon.cpuTime,
        diskIOBytes: daemon.diskIOBytes,
        physFootprint: daemon.physFootprint,
        listeningPorts: daemon.listeningPorts,
        establishedConnections: daemon.establishedConnections,
        inboundConnections: 0
    )
    let source = MutableProcessSource([swapped])
    let terminator = SpyTerminator()
    let clock = FakeTimeSource(reading(3700))
    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)

    let execSwapResult = await executor.execute(candidate, settings: CoreSettings())
    #expect(execSwapResult == .skipped(daemon.id, .gradle, .executableChanged))
    #expect(terminator.calls.isEmpty)
}

@Test func rejectsProcessThatBecameActiveViaInboundOrRates() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let activeInbound = gradleDaemon(inbound: 1)
    let source = MutableProcessSource([activeInbound])
    let terminator = SpyTerminator()
    let clock = FakeTimeSource(reading(3700))
    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)

    let inboundResult = await executor.execute(candidate, settings: CoreSettings())
    if case .skipped(let id, .gradle, .becameActive(let evidence)) = inboundResult {
        #expect(id == daemon.id)
        #expect(evidence.contains { $0.code == .clientConnections })
    } else {
        Issue.record("expected becameActive for inbound connection, got \(inboundResult)")
    }

    let cpuBurst = gradleDaemon(cpu: .seconds(5))
    source.set([cpuBurst])
    clock.set(reading(3730))
    let rateResult = await executor.execute(
        candidate,
        baseline: daemon,
        baselineTime: reading(3700),
        settings: CoreSettings()
    )
    if case .skipped(let id, .gradle, .becameActive(let evidence)) = rateResult {
        #expect(id == daemon.id)
        #expect(evidence.contains { $0.code == .cpuRate })
    } else {
        Issue.record("expected becameActive for CPU rate spike, got \(rateResult)")
    }
    #expect(terminator.calls.isEmpty)
}

@Test func executeBatchOrdersGradleBeforeKotlinAndRechecksLiveState() async throws {
    let gradle = gradleDaemon(pid: 4101, start: 1)
    let kotlin = kotlinDaemon(pid: 4150, start: 2)
    let gradleCandidate = try #require(makeSafeCandidate(for: gradle))
    let kotlinCandidate = try #require(makeSafeCandidate(for: kotlin))

    let source = MutableProcessSource([gradle, kotlin])
    let clock = FakeTimeSource(reading(3700))
    let terminator = SpyTerminator { target, _ in
        if target.tool == .gradle {
            // Simulate Kotlin automatically exiting along with Gradle shutdown.
            source.set([])
        }
        return .exited
    }
    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)
    let results = await executor.executeBatch([kotlinCandidate, gradleCandidate], settings: CoreSettings())

    #expect(results == [
        .exited(gradle.id, .gradle),
        .skipped(kotlin.id, .kotlinDaemon, .processExited)
    ])
    #expect(terminator.calls.map(\.target.tool) == [.gradle])

    // If Gradle stays alive and active, Kotlin must be skipped via relatedToolActive.
    let activeGradle = gradleDaemon(pid: 4101, start: 1, inbound: 1)
    source.set([activeGradle, kotlin])
    let skipTerminator = SpyTerminator()
    let batchWithActiveGradle = await CleanupExecutor(
        source: source, terminator: skipTerminator, time: clock, ownPID: 9999
    ).executeBatch([kotlinCandidate], settings: CoreSettings())

    if case .skipped(let id, .kotlinDaemon, .becameActive(let evidence)) = batchWithActiveGradle.first {
        #expect(id == kotlin.id)
        #expect(evidence.contains { $0.code == .relatedToolActive })
    } else {
        Issue.record("expected Kotlin skipped due to active Gradle, got \(batchWithActiveGradle)")
    }
    #expect(skipTerminator.calls.isEmpty)
}

@Test func timedOutTerminationDoesNotEscalate() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let source = MutableProcessSource([daemon])
    let clock = FakeTimeSource(reading(3700))
    let terminator = SpyTerminator { _, _ in .timedOut }
    let executor = CleanupExecutor(source: source, terminator: terminator, time: clock, ownPID: 9999)

    let result = await executor.execute(candidate, settings: CoreSettings())
    #expect(result == .timedOut(daemon.id, .gradle))
    #expect(terminator.calls.count == 1)
}

@Test func rejectsDisabledRulesIdentityMismatchSourceErrorAndSiblingBurst() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    let terminator = SpyTerminator()
    let clock = FakeTimeSource(reading(3700))

    let disabledSettings = CoreSettings(disabledRules: [.gradle])
    let disabledResult = await CleanupExecutor(
        source: MutableProcessSource([daemon]), terminator: terminator, time: clock, ownPID: 9999
    ).execute(candidate, settings: disabledSettings)
    #expect(disabledResult == .skipped(daemon.id, .gradle, .protected))

    let unsupported = gradleDaemon(version: "10.0")
    let unsupportedResult = await CleanupExecutor(
        source: MutableProcessSource([unsupported]), terminator: terminator, time: clock, ownPID: 9999
    ).execute(candidate, settings: CoreSettings())
    #expect(unsupportedResult == .skipped(daemon.id, .gradle, .identityChanged))

    struct FailingSource: ProcessSource {
        struct Boom: Error {}
        func snapshot(argvFor executableNames: Set<String>) async throws -> [ProcessSnapshot] { throw Boom() }
    }
    let failedResult = await CleanupExecutor(
        source: FailingSource(), terminator: terminator, time: clock, ownPID: 9999
    ).execute(candidate, settings: CoreSettings())
    if case .failed(let id, .gradle, _) = failedResult {
        #expect(id == daemon.id)
    } else {
        Issue.record("expected failed when snapshot throws, got \(failedResult)")
    }

    let kotlin = kotlinDaemon(pid: 4150, start: 2)
    let kotlinCandidate = try #require(makeSafeCandidate(for: kotlin))
    let quietGradle = gradleDaemon(pid: 4101, start: 1, cpu: .zero)
    let busyGradle = gradleDaemon(pid: 4101, start: 1, cpu: .seconds(5))
    let siblingResult = await CleanupExecutor(
        source: MutableProcessSource([busyGradle, kotlin]), terminator: terminator, time: clock, ownPID: 9999
    ).execute(
        kotlinCandidate,
        baselines: [quietGradle.id: quietGradle, kotlin.id: kotlin],
        baselineTime: reading(3670),
        settings: CoreSettings()
    )
    if case .skipped(let id, .kotlinDaemon, .becameActive(let evidence)) = siblingResult {
        #expect(id == kotlin.id)
        #expect(evidence.contains { $0.code == .relatedToolActive })
    } else {
        Issue.record("expected sibling Gradle CPU spike to block Kotlin cleanup, got \(siblingResult)")
    }
    #expect(terminator.calls.isEmpty)
}

@Test func disabledGradleRuleStillKeepsKotlinActiveDuringABuild() async throws {
    let building = gradleDaemon(pid: 4101, start: 1, inbound: 1)
    let kotlin = kotlinDaemon(pid: 4150, start: 2)
    let settings = CoreSettings(idleThreshold: .seconds(15 * 60), disabledRules: [.gradle])

    var engine = Engine()
    for sec in stride(from: 0.0, through: 1200, by: 30) {
        let states = engine.evaluate([building, kotlin], at: reading(sec), settings: settings)
        #expect(states[building.id] == .unknown, "a disabled rule is never judged")
        #expect(states[kotlin.id]?.isActive == true, "Kotlin must stay active while Gradle builds, at \(sec)s")
    }
    #expect(engine.manualCandidates.isEmpty)

    // Revalidation agrees: a Kotlin candidate is skipped while the disabled Gradle daemon has a client.
    let candidate = try #require(makeSafeCandidate(for: kotlin))
    let terminator = SpyTerminator()
    let result = await CleanupExecutor(
        source: MutableProcessSource([building, kotlin]), terminator: terminator,
        time: FakeTimeSource(reading(3700)), ownPID: 9999
    ).execute(candidate, settings: settings)
    guard case .skipped(_, .kotlinDaemon, .becameActive(let evidence)) = result else {
        Issue.record("expected Kotlin to be blocked by the busy Gradle daemon, got \(result)"); return
    }
    #expect(evidence.contains { $0.code == .relatedToolActive })
    #expect(terminator.calls.isEmpty)
}

@Test func revalidationWaitsForAMinimumRateWindow() async throws {
    let daemon = gradleDaemon()
    let candidate = try #require(makeSafeCandidate(for: daemon))
    // 2 ms of JVM housekeeping, 50 ms after the scan: 4% of a core if measured over that window.
    let source = MutableProcessSource([gradleDaemon(cpu: .milliseconds(2))])
    let clock = FakeTimeSource(reading(3700.05))
    let waited = Mutex<[Duration]>([])
    let terminator = SpyTerminator()
    let executor = CleanupExecutor(
        source: source, terminator: terminator, time: clock, ownPID: 9999,
        sleeper: { duration in
            waited.withLock { $0.append(duration) }
            clock.set(reading(3700.05 + duration / .seconds(1)))
        }
    )
    let result = await executor.execute(
        candidate, baseline: daemon, baselineTime: reading(3700), settings: CoreSettings()
    )
    #expect(result == .exited(daemon.id, .gradle))
    let slept = try #require(waited.withLock { $0 }.first)
    #expect(abs(slept / .milliseconds(1) - 2950) < 1, "slept \(slept)")
    #expect(waited.withLock { $0 }.count == 1)

    // A window that is already long enough is measured as is.
    waited.withLock { $0 = [] }
    clock.set(reading(3710))
    _ = await executor.execute(candidate, baseline: daemon, baselineTime: reading(3700), settings: CoreSettings())
    #expect(waited.withLock { $0 }.isEmpty)
}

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
    ).executeBatch([kotlinCandidate, gradleCandidate], settings: settings)
    #expect(results == [.exited(gradle.id, .gradle), .skipped(kotlin.id, .kotlinDaemon, .protected)])
    #expect(terminator.calls.map(\.target.tool) == [.gradle])
}

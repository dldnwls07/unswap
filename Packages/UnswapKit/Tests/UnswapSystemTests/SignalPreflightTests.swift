import Darwin
import Synchronization
import Testing
@testable import UnswapCore
@testable import UnswapSystem

/// Hands back the target instead of signaling, so the real preflight rules can be tested on it.
private final class CapturingTerminator: ProcessTerminator, Sendable {
    let captured = Mutex<RevalidatedTarget?>(nil)
    func terminate(_ target: RevalidatedTarget, grace: Duration) async -> TerminationOutcome {
        captured.withLock { $0 = target }
        return .exited
    }
}

private struct StaticSource: ProcessSource {
    let snapshots: [ProcessSnapshot]
    func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot] { snapshots }
}

private struct FixedTime: TimeSource {
    let reading: TimeReading
    func now() -> TimeReading { reading }
}

private func at(_ seconds: Double) -> TimeReading {
    TimeReading(wall: .seconds(1_764_000_000 + seconds), continuous: .seconds(seconds), suspending: .seconds(seconds))
}

private func revalidatedGradleTarget() async throws -> RevalidatedTarget {
    let daemon = ProcessSnapshot(
        id: ProcessIdentity(pid: 4101, startMicros: 1), parentPID: 1, executablePath: "/usr/bin/java",
        arguments: ["java", "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "8.10.2"],
        cpuTime: .zero, diskIOBytes: 0, physFootprint: 0, listeningPorts: [54123], establishedConnections: 18)
    var engine = Engine()
    var state = ProcessState.unknown
    for minute in 0...60 {
        state = engine.evaluate([daemon], at: at(Double(minute * 60)), settings: CoreSettings())[daemon.id] ?? .unknown
    }
    guard case .safeToClean(let candidate) = state else { throw CancellationError() }
    let terminator = CapturingTerminator()
    let executor = CleanupExecutor(
        source: StaticSource(snapshots: [daemon]), terminator: terminator, time: FixedTime(reading: at(3700)),
        ownPID: 9999
    )
    _ = await executor.execute(
        candidate, since: ScanObservation(snapshots: [daemon], time: at(3640)), settings: CoreSettings()
    )
    return try #require(terminator.captured.withLock { $0 })
}

@Test func preflightSignalsOnlyTheExactLiveProcess() async throws {
    let target = try await revalidatedGradleTarget()
    let uid: uid_t = 501
    func live(
        zombie: Bool = false, uid liveUID: uid_t = 501, start: UInt64 = 1,
        exe: String? = "/usr/bin/java", errno pathErrno: Int32 = 0
    ) -> SignalTerminator.LiveTarget {
        .init(isZombie: zombie, uid: liveUID, startMicros: start, executable: exe, pathErrno: pathErrno)
    }
    let decide = { (live: SignalTerminator.LiveTarget?, ownPID: PID) in
        SignalTerminator.preflightDecision(for: target, live: live, ownPID: ownPID, uid: uid)
    }

    #expect(decide(live(), 9999) == nil)
    #expect(decide(live(), 4101) == .failed("refused invalid target"))
    #expect(decide(nil, 9999) == .alreadyExited)
    #expect(SignalTerminator.preflightDecision(for: target, live: nil, bsdErrno: EPERM, ownPID: 9999, uid: uid)
        == .failed("target unavailable before signal: \(EPERM)"))
    #expect(SignalTerminator.preflightDecision(for: target, live: nil, bsdErrno: ESRCH, ownPID: 9999, uid: uid)
        == .alreadyExited)
    #expect(decide(live(zombie: true), 9999) == .alreadyExited)
    #expect(decide(live(uid: 0), 9999) == .failed("target identity changed before signal"))
    #expect(decide(live(start: 2), 9999) == .failed("target identity changed before signal"))
    #expect(decide(live(exe: nil, errno: ESRCH), 9999) == .alreadyExited)
    #expect(decide(live(exe: nil, errno: EPERM), 9999) == .failed("target executable unavailable before signal"))
    #expect(decide(live(exe: "/tmp/java"), 9999) == .failed("target executable changed before signal"))
}

@Test func terminationCoordinatorDefersExitEventsUntilSignalIsSent() async {
    let failedDuringIdle = TerminationCoordinator()
    failedDuringIdle.noteProcessExited()
    failedDuringIdle.complete(with: .failed("target identity changed before signal"))
    let idleFailure = await withCheckedContinuation { continuation in
        failedDuringIdle.start(continuation: continuation, source: nil, timeoutTask: nil)
    }
    #expect(idleFailure == .failed("target identity changed before signal"))

    let exitedBeforeSignal = TerminationCoordinator()
    exitedBeforeSignal.noteProcessExited()
    #expect(!exitedBeforeSignal.beginSignaling(taskCancelled: false))
    let beforeSignalOutcome = await withCheckedContinuation { continuation in
        exitedBeforeSignal.start(continuation: continuation, source: nil, timeoutTask: nil)
    }
    #expect(beforeSignalOutcome == .alreadyExited)

    let exitedDuringSignal = TerminationCoordinator()
    #expect(exitedDuringSignal.beginSignaling(taskCancelled: false))
    exitedDuringSignal.noteProcessExited()
    exitedDuringSignal.didSendSignal()
    let duringSignalOutcome = await withCheckedContinuation { continuation in
        exitedDuringSignal.start(continuation: continuation, source: nil, timeoutTask: nil)
    }
    #expect(duringSignalOutcome == .exited)

    let esrchAfterExitEvent = TerminationCoordinator()
    #expect(esrchAfterExitEvent.beginSignaling(taskCancelled: false))
    esrchAfterExitEvent.noteProcessExited()
    esrchAfterExitEvent.complete(with: .alreadyExited)
    let esrchOutcome = await withCheckedContinuation { continuation in
        esrchAfterExitEvent.start(continuation: continuation, source: nil, timeoutTask: nil)
    }
    #expect(esrchOutcome == .alreadyExited)

    let cancelledAfterIdleExit = TerminationCoordinator()
    cancelledAfterIdleExit.noteProcessExited()
    cancelledAfterIdleExit.cancelIfIdle()
    let cancelIdleOutcome = await withCheckedContinuation { continuation in
        cancelledAfterIdleExit.start(continuation: continuation, source: nil, timeoutTask: nil)
    }
    #expect(cancelIdleOutcome == .failed("cancelled"))

    let watchedExit = TerminationCoordinator()
    #expect(watchedExit.beginSignaling(taskCancelled: false))
    watchedExit.cancelIfIdle() // Ignored once signaling has started.
    watchedExit.didSendSignal()
    watchedExit.noteProcessExited()
    let watchedOutcome = await withCheckedContinuation { continuation in
        watchedExit.start(continuation: continuation, source: nil, timeoutTask: nil)
    }
    #expect(watchedOutcome == .exited)
}

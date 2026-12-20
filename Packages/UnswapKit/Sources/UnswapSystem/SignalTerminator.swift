import Darwin
import Dispatch
import Foundation
import Synchronization
import UnswapCore

extension CleanupExecutor {
    /// The live executor used by the app and the CLI: signals through `SignalTerminator` and never targets
    /// this process.
    public static func signaling(
        source: any ProcessSource, time: any TimeSource, registry: RuleRegistry
    ) -> CleanupExecutor {
        CleanupExecutor(
            source: source, terminator: SignalTerminator(), time: time, registry: registry, ownPID: getpid()
        )
    }
}

public struct SignalTerminator: ProcessTerminator, Sendable {
    public init() {}

    public func terminate(_ target: RevalidatedTarget, grace: Duration) async -> TerminationOutcome {
        guard !Task.isCancelled else { return .failed("cancelled") }
        if let rejected = preflightCheck(target) {
            return rejected
        }

        let coordinator = TerminationCoordinator()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                dispatchAndWatch(target: target, grace: grace, coordinator: coordinator, continuation: continuation)
            }
        } onCancel: {
            coordinator.complete(with: .failed("cancelled"))
        }
    }

    private func dispatchAndWatch(
        target: RevalidatedTarget,
        grace: Duration,
        coordinator: TerminationCoordinator,
        continuation: CheckedContinuation<TerminationOutcome, Never>
    ) {
        if Task.isCancelled || coordinator.isCompleted {
            coordinator.complete(with: .failed("cancelled"))
            coordinator.start(continuation: continuation, source: nil, timeoutTask: nil)
            return
        }

        let pid = target.identity.pid
        let queue = DispatchQueue(label: "io.github.dldnwls07.unswap.signal-terminator")
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler {
            coordinator.complete(with: .exited)
        }
        // Watch before signaling so an immediate exit cannot race past the listener.
        source.resume()

        if Task.isCancelled || coordinator.isCompleted {
            coordinator.complete(with: .failed("cancelled"))
            coordinator.start(continuation: continuation, source: source, timeoutTask: nil)
            return
        }

        if Darwin.kill(pid, SIGTERM) != 0 {
            let err = errno
            coordinator.complete(with: err == ESRCH ? .alreadyExited : .failed("signal error: \(err)"))
            coordinator.start(continuation: continuation, source: source, timeoutTask: nil)
            return
        }

        let clampedGrace = grace < .zero ? .zero : grace
        let timeoutTask = Task {
            do {
                try await Task.sleep(for: clampedGrace)
                coordinator.complete(with: .timedOut)
            } catch {
                // Cancellation is driven by coordinator cleanup or outer task cancellation.
            }
        }

        coordinator.start(continuation: continuation, source: source, timeoutTask: timeoutTask)
    }

    private func preflightCheck(_ target: RevalidatedTarget) -> TerminationOutcome? {
        let pid = target.identity.pid
        guard pid > 1, pid != getpid() else {
            return Self.preflightDecision(for: target, live: nil, ownPID: getpid(), uid: getuid())
        }
        var info = proc_bsdinfo()
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, bsdSize) == bsdSize else {
            return .alreadyExited
        }
        let isZombie = info.pbi_status == UInt32(SZOMB)
        let startMicros = UInt64(info.pbi_start_tvsec) * 1_000_000 + UInt64(info.pbi_start_tvusec)
        // Read the path only of our own, same-start process; anything else is refused before it matters.
        var executable: String?
        var pathErrno: Int32 = 0
        if !isZombie, info.pbi_uid == getuid(), startMicros == target.identity.startMicros {
            var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
            let pathLen = path.withUnsafeMutableBytes {
                proc_pidpath(pid, $0.baseAddress, UInt32($0.count))
            }
            pathErrno = pathLen > 0 ? 0 : errno
            executable = pathLen > 0 ? String(decoding: path.prefix { $0 != 0 }, as: Unicode.UTF8.self) : nil
        }
        let live = LiveTarget(
            isZombie: isZombie, uid: info.pbi_uid, startMicros: startMicros,
            executable: executable, pathErrno: pathErrno
        )
        return Self.preflightDecision(for: target, live: live, ownPID: getpid(), uid: getuid())
    }

    /// What the kernel reported about the target just before signaling.
    struct LiveTarget: Equatable {
        let isZombie: Bool
        let uid: uid_t
        let startMicros: UInt64
        /// nil when `proc_pidpath` failed; `pathErrno` says why.
        let executable: String?
        let pathErrno: Int32
    }

    /// The last check before `kill()`: nil means signal. Pure, so every refusal is unit-tested.
    static func preflightDecision(
        for target: RevalidatedTarget, live: LiveTarget?, ownPID: PID, uid: uid_t
    ) -> TerminationOutcome? {
        let pid = target.identity.pid
        guard pid > 1, pid != ownPID else { return .failed("refused invalid target") }
        guard let live, !live.isZombie else { return .alreadyExited }
        guard live.uid == uid, live.startMicros == target.identity.startMicros else {
            return .failed("target identity changed before signal")
        }
        guard let executable = live.executable else {
            return live.pathErrno == ESRCH ? .alreadyExited : .failed("target executable unavailable before signal")
        }
        guard executable == target.executablePath else {
            return .failed("target executable changed before signal")
        }
        return nil
    }
}

private final class TerminationCoordinator: Sendable {
    private struct State: @unchecked Sendable {
        var continuation: CheckedContinuation<TerminationOutcome, Never>?
        var source: (any DispatchSourceProcess)?
        var timeoutTask: Task<Void, Never>?
        var outcome: TerminationOutcome?
    }

    private struct PendingCleanup: @unchecked Sendable {
        let continuation: CheckedContinuation<TerminationOutcome, Never>?
        let source: (any DispatchSourceProcess)?
        let timeoutTask: Task<Void, Never>?
    }

    private let lock = Mutex(State())

    var isCompleted: Bool {
        lock.withLock { $0.outcome != nil }
    }

    func start(
        continuation: CheckedContinuation<TerminationOutcome, Never>,
        source: (any DispatchSourceProcess)?,
        timeoutTask: Task<Void, Never>?
    ) {
        let earlyOutcome = lock.withLock { state -> TerminationOutcome? in
            if let decided = state.outcome {
                return decided
            }
            state.continuation = continuation
            state.source = source
            state.timeoutTask = timeoutTask
            return nil
        }

        if let earlyOutcome {
            source?.cancel()
            timeoutTask?.cancel()
            continuation.resume(returning: earlyOutcome)
        }
    }

    func complete(with outcome: TerminationOutcome) {
        let pending = lock.withLock { state -> PendingCleanup? in
            guard state.outcome == nil else { return nil }
            state.outcome = outcome
            let cleanup = PendingCleanup(
                continuation: state.continuation,
                source: state.source,
                timeoutTask: state.timeoutTask
            )
            state.continuation = nil
            state.source = nil
            state.timeoutTask = nil
            return cleanup
        }

        pending?.source?.cancel()
        pending?.timeoutTask?.cancel()
        pending?.continuation?.resume(returning: outcome)
    }
}

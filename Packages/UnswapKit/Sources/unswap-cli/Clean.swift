import Darwin
import Foundation
import UnswapCore
import UnswapSystem

struct CleanOptions {
    let pid: PID
    let dryRun: Bool
    let interval: Double

    init?(_ arguments: ArraySlice<String>) {
        var iterator = arguments.makeIterator()
        var parsedPID: PID?
        var isDryRun = false
        var sampleInterval = 3.0

        while let option = iterator.next() {
            switch option {
            case "--dry-run":
                isDryRun = true
            case "--interval":
                guard let value = iterator.next().flatMap(Double.init),
                      value.isFinite, value > 0, value < Double(Int64.max) else { return nil }
                sampleInterval = value
            default:
                guard parsedPID == nil, !option.hasPrefix("-"),
                      let value = PID(option), value > 0 else { return nil }
                parsedPID = value
            }
        }

        guard let pid = parsedPID else { return nil }
        self.pid = pid
        self.dryRun = isDryRun
        self.interval = sampleInterval
    }
}

func runClean(_ options: CleanOptions) async throws -> Int32 {
    let sample = try await ScanSample.take(interval: options.interval)
    guard let process = sample.tree.processes[options.pid] else {
        throw CommandError.unavailable(options.pid)
    }

    guard let diagnosis = sample.diagnoses[process.id] else {
        print("PID \(options.pid) is unknown (no matching rule). Refusing cleanup.")
        return 1
    }

    printSummary(process: process, diagnosis: diagnosis)
    if let refusal = eligibilityFailure(for: diagnosis, pid: options.pid) {
        print(refusal)
        return 1
    }

    if options.dryRun {
        print("Dry run: eligible for manual cleanup after 90s quiet observation (SIGTERM only; no signal sent).")
        return 0
    }

    return try await performObservedCleanup(identity: process.id, diagnosis: diagnosis)
}

private func printSummary(process: ProcessSnapshot, diagnosis: ProcessDiagnosis) {
    let version = diagnosis.match.version ?? "unknown"
    let memory = ByteCountFormatter.string(fromByteCount: Int64(clamping: process.physFootprint), countStyle: .memory)
    print("PID \(process.id.pid) · \(diagnosis.toolName) \(version) · \(memory) · \(diagnosis.state.code)")
}

private func eligibilityFailure(for diagnosis: ProcessDiagnosis, pid: PID) -> String? {
    if diagnosis.state == .protected {
        return "PID \(pid) is protected by settings. Refusing cleanup."
    }
    if !diagnosis.support.allowsCleanup(version: diagnosis.match.version) {
        return "PID \(pid) (\(diagnosis.toolName)) is detect-only and cannot be cleaned."
    }
    if diagnosis.state.isActive {
        return "PID \(pid) (\(diagnosis.toolName)) is currently active. Refusing cleanup."
    }
    return nil
}

private struct ObservationSnapshot {
    let candidate: SafeCandidate
    let snapshots: [ProcessSnapshot]
    let baselineMap: [ProcessIdentity: ProcessSnapshot]
    let baselineTime: TimeReading
}

private func performObservedCleanup(identity: ProcessIdentity, diagnosis: ProcessDiagnosis) async throws -> Int32 {
    let source = LibprocSource()
    let time = SystemTimeSource()
    let settings = SettingsStore().current()
    let historyStore = JSONLHistoryStore()
    var engine = Engine()

    guard let observed = try await observeQuietCandidate(
        identity: identity,
        source: source,
        time: time,
        settings: settings,
        engine: &engine
    ) else {
        return 1
    }

    let executor = CleanupExecutor(
        source: source,
        terminator: SignalTerminator(),
        time: time,
        registry: engine.registry,
        ownPID: getpid()
    )
    let result = await executor.execute(
        observed.candidate,
        baselines: observed.baselineMap,
        baselineTime: observed.baselineTime,
        settings: settings
    )
    let recorder = CleanupRecorder(source: source, time: time, history: historyStore, registry: engine.registry)
    let entry = await recorder.measureAndRecord(
        result: result,
        beforeSnapshots: observed.snapshots,
        settings: settings,
        measureDelay: .seconds(10)
    )
    return reportOutcome(result: result, entry: entry, toolName: diagnosis.toolName)
}

private func observeQuietCandidate(
    identity: ProcessIdentity,
    source: LibprocSource,
    time: SystemTimeSource,
    settings: CoreSettings,
    engine: inout Engine
) async throws -> ObservationSnapshot? {
    let argvNames = engine.registry.argvExecutableNames
    var previousTime = time.now()
    var previousSnapshots = try await source.snapshot(argvFor: argvNames)
    var states = engine.evaluate(previousSnapshots, at: previousTime, settings: settings)
    guard states[identity] != nil else {
        print("PID \(identity.pid) exited before cleanup observation completed.")
        return nil
    }

    let stepDelay = IdlePolicy().quietWindow / 3
    for step in 1...3 {
        writeStderr("Observing PID \(identity.pid) (\(step)/3)...\n")
        try await Task.sleep(for: stepDelay, tolerance: .zero)

        let baselineTime = previousTime
        let baselineSnapshots = previousSnapshots
        let now = time.now()
        let snapshots = try await source.snapshot(argvFor: argvNames)
        states = engine.evaluate(snapshots, at: now, settings: settings)

        if let failure = stepFailure(state: states[identity], pid: identity.pid) {
            print(failure)
            return nil
        }

        previousTime = now
        previousSnapshots = snapshots
        if step == 3, let candidate = engine.manualCandidates[identity] {
            let baselineMap = Dictionary(baselineSnapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return ObservationSnapshot(
                candidate: candidate,
                snapshots: snapshots,
                baselineMap: baselineMap,
                baselineTime: baselineTime
            )
        }
    }

    print("PID \(identity.pid) did not meet quiet manual cleanup criteria.")
    return nil
}

private func stepFailure(state: ProcessState?, pid: PID) -> String? {
    guard let state else {
        return "PID \(pid) exited before cleanup could run."
    }
    switch state {
    case .protected:
        return "PID \(pid) became protected. Stopping."
    case .active:
        return "PID \(pid) resumed activity during observation. Stopping."
    case .unknown:
        return "PID \(pid) is no longer recognized. Stopping."
    default:
        return nil
    }
}

private func reportOutcome(result: CleanupResult, entry: CleanupHistoryEntry, toolName: String) -> Int32 {
    switch result {
    case .exited(let identity, _):
        print("Stopped PID \(identity.pid) (\(toolName)) via SIGTERM.")
    case .alreadyExited(let identity, _):
        print("PID \(identity.pid) (\(toolName)) had already exited.")
    case .timedOut(let identity, _):
        print("Timed out waiting for PID \(identity.pid) to exit (no SIGKILL sent).")
        return 1
    case .skipped(let identity, _, let reason):
        print("Skipped PID \(identity.pid): \(reason)")
        return 1
    case .failed(let identity, _, let message):
        print("Failed to clean PID \(identity.pid): \(message)")
        return 1
    }

    if let reclaimed = entry.reclaimedMemoryBytes {
        let formatted = ByteCountFormatter.string(fromByteCount: Int64(clamping: reclaimed), countStyle: .memory)
        print("Reclaimed memory (10s check): \(formatted)")
    }
    if entry.respawned {
        print("Warning: a new \(toolName) process spawned within 10s.")
    }
    return 0
}

private func writeStderr(_ message: String) {
    try? FileHandle.standardError.write(contentsOf: Data(message.utf8))
}

private extension ProcessState {
    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

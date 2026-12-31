import Darwin
import Foundation
import UnswapCore
import UnswapSystem

struct CleanOptions: Equatable {
    let pid: PID
    let dryRun: Bool
    let interval: Double

    init(_ arguments: ArraySlice<String>) throws(ArgumentError) {
        let parsed = try parsePIDCommand(arguments, flags: ["--dry-run"])
        pid = parsed.pid
        interval = parsed.interval
        dryRun = parsed.flags.contains("--dry-run")
    }
}

func runClean(_ options: CleanOptions) async throws -> Int32 {
    let settings = SettingsStore().current()
    let sample = try await ScanSample.take(interval: options.interval, settings: settings)
    guard let process = sample.tree.processes[options.pid] else {
        throw CommandError.unavailable(options.pid)
    }

    guard let diagnosis = sample.diagnoses[process.id] else {
        writeCLIStderr("PID \(options.pid) is unknown (no matching rule). Refusing cleanup.")
        return 1
    }

    printSummary(process: process, diagnosis: diagnosis)
    if let refusal = eligibilityFailure(
        for: diagnosis, process: process, tree: sample.tree, settings: settings, diagnoses: sample.diagnoses
    ) {
        writeCLIStderr(refusal)
        return 1
    }

    if options.dryRun {
        print("Dry run: eligible for manual cleanup after 90s quiet observation (SIGTERM only; no signal sent).")
        return 0
    }

    return try await performObservedCleanup(identity: process.id, diagnosis: diagnosis)
}

func formatProcessSummary(
    pid: PID, toolName: String, version: String?, memoryBytes: UInt64, stateCode: String
) -> String {
    let versionText = version.map { " \($0)" } ?? ""
    let memory = ByteCountFormatter.string(fromByteCount: Int64(clamping: memoryBytes), countStyle: .memory)
    return "PID \(pid) · \(toolName)\(versionText) · \(memory) · \(stateCode)"
}

func printSummary(process: ProcessSnapshot, diagnosis: ProcessDiagnosis) {
    print(formatProcessSummary(
        pid: process.id.pid,
        toolName: diagnosis.toolName,
        version: diagnosis.match.version,
        memoryBytes: process.physFootprint,
        stateCode: diagnosis.state.code
    ))
}

private func eligibilityFailure(
    for diagnosis: ProcessDiagnosis,
    process: ProcessSnapshot,
    tree: ProcessTree,
    settings: CoreSettings,
    diagnoses: [ProcessIdentity: ProcessDiagnosis]
) -> String? {
    let pid = process.id.pid
    if diagnosis.state == .protected
        || settings.protectedIdentities.contains(process.id)
        || settings.protectedTools.contains(diagnosis.match.tool)
        || settings.disabledRules.contains(diagnosis.match.tool) {
        return "PID \(pid) is protected or disabled by settings. Refusing cleanup."
    }
    let matched = RuleRegistry.standard.match(process, in: tree)
    guard let (rule, match) = matched,
          rule.manualCleanupPlan(for: process, match: match, in: tree) != nil else {
        if let (rule, match) = matched, case .cleanup(let majors) = rule.support {
            return formatUnsupportedVersionRefusal(
                pid: pid, toolName: diagnosis.toolName, version: match.version, supportedMajors: Array(majors)
            )
        }
        if let root = cleanableAncestor(of: process, in: tree) {
            return "PID \(pid) (\(diagnosis.toolName)) was launched by PID \(root). Clean PID \(root) instead."
        }
        return formatDetectOnlyRefusal(
            pid: pid, tool: diagnosis.match.tool, toolName: diagnosis.toolName,
            looksLikeService: process.parentPID == 1 && process.mayBeService)
    }
    if diagnosis.state.isActive {
        return "PID \(pid) (\(diagnosis.toolName)) is currently active. Refusing cleanup."
    }
    // Quietness takes the 90s observation; protection, clients, or unknown children show now.
    if !rule.support.isCleanupSupported {
        guard let launched = tree.descendants(of: pid) else {
            return "PID \(pid) (\(diagnosis.toolName)) launched a process that is in use or cannot be checked. "
                + "Refusing cleanup."
        }
        let hasProtected = launched.contains { child in
            settings.protectedIdentities.contains(child.id)
                || RuleRegistry.standard.match(child, in: tree).map {
                    settings.protectedTools.contains($0.rule.id)
                } == true
        }
        if hasProtected {
            return "PID \(pid) (\(diagnosis.toolName)) launched a protected process. Refusing cleanup."
        }
        // Fail closed when a child is absent from `diagnoses` (unmatched or belonging to a disabled rule).
        guard tree.areDescendantsQuiet(
            launched,
            devServers: rule.mayStopDevServers(with: process, in: tree),
            isQuiet: { child in diagnoses[child.id].map { !$0.state.isActive } ?? false }
        ) else {
            return "PID \(pid) (\(diagnosis.toolName)) launched a process that is in use or cannot be checked. "
                + "Refusing cleanup."
        }
    }
    return nil
}

func formatUnsupportedVersionRefusal(pid: PID, toolName: String, version: String?, supportedMajors: [Int]) -> String {
    let majors = supportedMajors.sorted().map(String.init).joined(separator: ", ")
    return "PID \(pid) (\(toolName)) version \(version ?? "unknown") is not supported for cleanup "
        + "(supports major versions \(majors)). Refusing cleanup."
}

/// The `npm run dev` above a server found by its port: stopping that one ends the server too.
private func cleanableAncestor(of process: ProcessSnapshot, in tree: ProcessTree) -> PID? {
    var current = process
    for _ in 0..<8 {
        guard let parent = tree.processes[current.parentPID],
              let (rule, match) = RuleRegistry.standard.match(parent, in: tree) else { return nil }
        if !rule.support.isCleanupSupported, rule.manualCleanupPlan(for: parent, match: match, in: tree) != nil {
            return parent.id.pid
        }
        current = parent
    }
    return nil
}

func formatDetectOnlyRefusal(pid: PID, tool: ToolID, toolName: String, looksLikeService: Bool) -> String {
    switch tool {
    case .mcp where looksLikeService, .node where looksLikeService, .python where looksLikeService:
        "PID \(pid) (\(toolName)) looks like a service that launchd runs, or was detached on purpose. Refusing cleanup."
    case .mcp:
        "PID \(pid) (mcp) can be cleaned only after its launching app exited and with no listening ports."
    case .node, .python:
        "PID \(pid) (\(toolName)) can be cleaned only when it is a Vite, Next.js, uvicorn or http.server dev server "
            + "whose launching app exited."
    default:
        "PID \(pid) (\(toolName)) is detect-only and cannot be cleaned."
    }
}

private struct ObservationSnapshot {
    let candidate: SafeCandidate
    /// The scan before the one that made the candidate: revalidation measures ~30 s of activity since it.
    let baseline: ScanObservation
    /// The latest scan, recorded as the memory before cleanup.
    let latestSnapshots: [ProcessSnapshot]
}

private func performObservedCleanup(identity: ProcessIdentity, diagnosis: ProcessDiagnosis) async throws -> Int32 {
    let source = LibprocSource()
    let time = SystemTimeSource()
    let settingsStore = SettingsStore()
    let historyStore = JSONLHistoryStore()
    var engine = Engine()

    guard let observed = try await observeQuietCandidate(
        identity: identity,
        source: source,
        time: time,
        settingsSource: settingsStore,
        engine: &engine
    ) else {
        return 1
    }

    let executor = CleanupExecutor.signaling(source: source, time: time, registry: engine.registry)
    let result = await executor.execute(observed.candidate, since: observed.baseline, settings: settingsStore)
    let recorder = CleanupRecorder(source: source, time: time, history: historyStore, registry: engine.registry)
    let recorded = await recorder.recordBatch(
        results: [result],
        beforeSnapshots: observed.latestSnapshots,
        settings: settingsStore.current(),
        measureDelay: .seconds(10)
    )
    if let error = recorded.writeError {
        writeCLIStderr("Warning: could not save cleanup history: \(error.localizedDescription)")
    }
    return reportOutcome(result: result, entry: recorded.entries[0], toolName: diagnosis.toolName)
}

private func observeQuietCandidate(
    identity: ProcessIdentity,
    source: LibprocSource,
    time: SystemTimeSource,
    settingsSource: some SettingsSource,
    engine: inout Engine
) async throws -> ObservationSnapshot? {
    let argvSelector = engine.registry.argvSelector
    var previousTime = time.now()
    var previousSnapshots = try await source.snapshot(argvFor: argvSelector)
    var states = engine.evaluate(previousSnapshots, at: previousTime, settings: settingsSource.current())
    guard states[identity] != nil else {
        writeCLIStderr("PID \(identity.pid) exited before cleanup observation completed.")
        return nil
    }

    let stepDelay = IdlePolicy().quietWindow / 3
    for step in 1...3 {
        writeCLIStderr("Observing PID \(identity.pid) (\(step)/3)...")
        try await Task.sleep(for: stepDelay, tolerance: .zero)

        let baselineTime = previousTime
        let baselineSnapshots = previousSnapshots
        let now = time.now()
        let snapshots = try await source.snapshot(argvFor: argvSelector)
        states = engine.evaluate(snapshots, at: now, settings: settingsSource.current())

        if let failure = stepFailure(state: states[identity], pid: identity.pid) {
            writeCLIStderr(failure)
            return nil
        }

        previousTime = now
        previousSnapshots = snapshots
        if step == 3, let candidate = engine.manualCandidates[identity] {
            return ObservationSnapshot(
                candidate: candidate,
                baseline: ScanObservation(snapshots: baselineSnapshots, time: baselineTime),
                latestSnapshots: snapshots
            )
        }
    }

    writeCLIStderr("PID \(identity.pid) did not meet quiet manual cleanup criteria.")
    return nil
}

// Presentation-only helpers kept separate from UnswapCore enums so UnswapCLITests can cover every message.
enum CleanStepInterruption: Equatable {
    case exited
    case protected
    case active
    case unknown
}

struct CleanOutcomeReport: Equatable {
    let stdoutLines: [String]
    let stderrLine: String?
    let exitCode: Int32
}

func formatStepFailure(_ interruption: CleanStepInterruption, pid: PID) -> String {
    switch interruption {
    case .exited: "PID \(pid) exited before cleanup could run."
    case .protected: "PID \(pid) became protected. Stopping."
    case .active: "PID \(pid) resumed activity during observation. Stopping."
    case .unknown: "PID \(pid) is no longer recognized. Stopping."
    }
}

private func stepFailure(state: ProcessState?, pid: PID) -> String? {
    guard let state else {
        return formatStepFailure(.exited, pid: pid)
    }
    switch state {
    case .protected: return formatStepFailure(.protected, pid: pid)
    case .active: return formatStepFailure(.active, pid: pid)
    case .unknown: return formatStepFailure(.unknown, pid: pid)
    default: return nil
    }
}

func formatSuccessOutcome(
    pid: PID,
    toolName: String,
    alreadyExited: Bool,
    reclaimedMemoryBytes: UInt64?,
    respawned: Bool
) -> CleanOutcomeReport {
    var lines = [alreadyExited
        ? "PID \(pid) (\(toolName)) had already exited."
        : "Stopped PID \(pid) (\(toolName)) via SIGTERM."]
    if let reclaimed = reclaimedMemoryBytes {
        let formatted = ByteCountFormatter.string(fromByteCount: Int64(clamping: reclaimed), countStyle: .memory)
        lines.append("Reclaimed memory (10s check): \(formatted)")
    }
    if respawned {
        lines.append("Warning: a new \(toolName) process spawned within 10s.")
    }
    return CleanOutcomeReport(stdoutLines: lines, stderrLine: nil, exitCode: 0)
}

enum CleanFailureKind: Equatable {
    case timedOut
    case skipped
    case failed
}

func formatFailureOutcome(pid: PID, detail: String, kind: CleanFailureKind) -> CleanOutcomeReport {
    let message: String
    switch kind {
    case .timedOut:
        message = "Timed out waiting for PID \(pid) to exit (no SIGKILL sent)."
    case .skipped:
        message = "Skipped PID \(pid): \(detail)"
    case .failed:
        message = "Failed to clean PID \(pid): \(detail)"
    }
    return CleanOutcomeReport(stdoutLines: [], stderrLine: message, exitCode: 1)
}

private func reportOutcome(result: CleanupResult, entry: CleanupHistoryEntry, toolName: String) -> Int32 {
    let report: CleanOutcomeReport
    switch result {
    case .exited(let identity, _):
        report = formatSuccessOutcome(
            pid: identity.pid,
            toolName: toolName,
            alreadyExited: false,
            reclaimedMemoryBytes: entry.reclaimedMemoryBytes,
            respawned: entry.respawned
        )
    case .alreadyExited(let identity, _):
        report = formatSuccessOutcome(
            pid: identity.pid,
            toolName: toolName,
            alreadyExited: true,
            reclaimedMemoryBytes: entry.reclaimedMemoryBytes,
            respawned: entry.respawned
        )
    case .timedOut(let identity, _):
        report = formatFailureOutcome(pid: identity.pid, detail: "", kind: .timedOut)
    case .skipped(let identity, _, let reason):
        report = formatFailureOutcome(pid: identity.pid, detail: "\(reason)", kind: .skipped)
    case .failed(let identity, _, let message):
        report = formatFailureOutcome(pid: identity.pid, detail: message, kind: .failed)
    }
    for line in report.stdoutLines { print(line) }
    if let errorLine = report.stderrLine { writeCLIStderr(errorLine) }
    return report.exitCode
}

private extension ProcessState {
    var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

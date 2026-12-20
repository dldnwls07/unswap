import Darwin
import Foundation
import UnswapCore
import UnswapSystem

actor GuardianScanner {
    private var engine = Engine()
    private let source = LibprocSource()
    private let time = SystemTimeSource()
    private let historyStore = JSONLHistoryStore()
    private var latestCandidates: [ProcessIdentity: SafeCandidate] = [:]
    private var latestManualCandidates: [ProcessIdentity: SafeCandidate] = [:]
    private var latestSnapshots: [ProcessIdentity: ProcessSnapshot] = [:]
    private var latestSnapshotList: [ProcessSnapshot] = []
    private var latestScanTime: TimeReading?

    func scan(settings: CoreSettings) async throws -> [GuardianProcess] {
        let snapshots = try await source.snapshot(argvFor: engine.registry.argvSelector)
        try Task.checkCancellation()
        let now = time.now()
        let states = engine.evaluate(snapshots, at: now, settings: settings)
        latestScanTime = now
        latestSnapshotList = snapshots
        latestSnapshots = Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        latestManualCandidates = engine.manualCandidates
        latestCandidates = states.reduce(into: [:]) { partialResult, entry in
            if case .safeToClean(let candidate) = entry.value {
                partialResult[entry.key] = candidate
            }
        }

        let tree = ProcessTree(snapshots)
        let rows = snapshots.compactMap { process -> GuardianProcess? in
            guard let state = states[process.id], state != .unknown,
                  let (match, support) = engine.latestMatches[process.id] else { return nil }
            let descriptor = ProcessDescriptor.describe(process, in: tree, match: match)
            return GuardianProcess(
                id: process.id,
                match: match,
                descriptor: descriptor,
                state: state,
                evidence: engine.latestEvidence[process.id] ?? [],
                support: support,
                canCleanManually: latestManualCandidates[process.id] != nil,
                memoryBytes: process.physFootprint,
                listeningPorts: process.listeningPorts,
                inboundConnections: process.inboundConnections,
                establishedConnections: process.establishedConnections,
                workingDirectory: process.workingDirectory
            )
        }
        return Self.foldingLaunchedChildren(rows, tree: tree).sorted(by: sortOrder)
    }

    /// Detect-only rows fold by `ProcessTree.launchGroups`: the root keeps its title, the row shows the most
    /// active member's Core state and every member's ports, memory, and connections.
    /// Gradle and Kotlin rows are cleanup targets and never fold.
    private static func foldingLaunchedChildren(_ rows: [GuardianProcess], tree: ProcessTree) -> [GuardianProcess] {
        let detectOnly = Dictionary(
            rows.filter { !$0.cleanupTool }.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let folded = tree.launchGroups(detectOnly.mapValues(\.state)).compactMap { group -> GuardianProcess? in
            guard let root = detectOnly[group.root], let shown = detectOnly[group.representative] else { return nil }
            let members = group.members.compactMap { detectOnly[$0] }
            return GuardianProcess(
                id: root.id,
                match: root.match,
                descriptor: root.descriptor,
                state: shown.state,
                evidence: shown.evidence,
                support: root.support,
                canCleanManually: root.canCleanManually,
                memoryBytes: members.reduce(0) { $0 &+ $1.memoryBytes },
                childCount: members.count - 1,
                listeningPorts: Set(members.flatMap(\.listeningPorts)).sorted(),
                inboundConnections: members.reduce(0) { $0 + $1.inboundConnections },
                establishedConnections: members.reduce(0) { $0 + $1.establishedConnections },
                workingDirectory: root.workingDirectory
            )
        }
        return rows.filter(\.cleanupTool) + folded
    }

    func resetActivity() {
        engine.resetActivity()
        latestCandidates = [:]
        latestManualCandidates = [:]
    }

    private var executor: CleanupExecutor {
        CleanupExecutor(
            source: source, terminator: SignalTerminator(), time: time, registry: engine.registry, ownPID: getpid()
        )
    }

    /// `tool` comes from the row the user acted on, so a stale click is recorded under the right tool.
    func clean(
        identity: ProcessIdentity, tool: ToolID, settings: some SettingsSource
    ) async -> (result: CleanupResult, beforeSnapshots: [ProcessSnapshot]) {
        guard let candidate = latestCandidates[identity] ?? latestManualCandidates[identity],
              let scanTime = latestScanTime else {
            return (.skipped(identity, tool, .identityChanged), latestSnapshotList)
        }
        let snapshotsBefore = latestSnapshotList
        let result = await executor.execute(
            candidate, baselines: latestSnapshots, baselineTime: scanTime, settings: settings
        )
        return (result, snapshotsBefore)
    }

    func cleanAllReady(
        settings: some SettingsSource, only identities: Set<ProcessIdentity>? = nil
    ) async -> (results: [CleanupResult], beforeSnapshots: [ProcessSnapshot]) {
        let candidates = latestCandidates.values.filter { identities?.contains($0.identity) ?? true }
        guard !candidates.isEmpty, let scanTime = latestScanTime else { return ([], latestSnapshotList) }
        let snapshotsBefore = latestSnapshotList
        let results = await executor.executeBatch(
            candidates, baselines: latestSnapshots, baselineTime: scanTime, settings: settings
        )
        return (results, snapshotsBefore)
    }

    func recordBatchCleanup(
        results: [CleanupResult], beforeSnapshots: [ProcessSnapshot], settings: CoreSettings
    ) async -> (history: [CleanupHistoryEntry]?, saved: Bool) {
        let recorder = CleanupRecorder(source: source, time: time, history: historyStore, registry: engine.registry)
        let recorded = await recorder.recordBatch(
            results: results, beforeSnapshots: beforeSnapshots, settings: settings, measureDelay: .seconds(10)
        )
        return (try? await loadHistory(limit: 50), recorded.writeError == nil)
    }

    /// Throws when the file exists but cannot be read, so the app can say so instead of showing it empty.
    func loadHistory(limit: Int = 50) async throws -> [CleanupHistoryEntry] {
        try await historyStore.recent(limit: limit)
    }

    func clearHistory() async throws {
        try await historyStore.clear()
    }

    private func sortOrder(_ lhs: GuardianProcess, _ rhs: GuardianProcess) -> Bool {
        if lhs.ready != rhs.ready { return lhs.ready }
        if lhs.cleanupTool != rhs.cleanupTool { return lhs.cleanupTool }
        if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
        return lhs.id.pid < rhs.id.pid
    }
}

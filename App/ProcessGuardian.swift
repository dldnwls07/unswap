import Darwin
import Foundation
import SwiftUI
import UnswapCore
import UnswapSystem

struct GuardianProcess: Identifiable, Sendable {
    let id: ProcessIdentity
    let match: ToolMatch
    let descriptor: ProcessDescriptor
    var state: ProcessState
    var evidence: [Evidence]
    let canCleanVersion: Bool
    let canCleanManually: Bool
    /// Includes folded child processes; see `GuardianScanner.foldingLaunchedChildren`.
    var memoryBytes: UInt64
    var childCount = 0
    let listeningPorts: [UInt16]
    let inboundConnections: Int
    let establishedConnections: Int
    let workingDirectory: String?

    nonisolated var cleanupTool: Bool { match.tool == .gradle || match.tool == .kotlinDaemon }

    nonisolated var ready: Bool {
        if case .safeToClean = state { return true }
        return false
    }

    nonisolated var isActive: Bool {
        if case .active = state { return true }
        return false
    }

    nonisolated var isProtected: Bool { state == .protected }

    var primaryTitle: String {
        if cleanupTool {
            let base = match.tool.englishLabel
            return match.version.map { "\(base) \($0)" } ?? base
        }
        return descriptor.detail ?? descriptor.projectName ?? match.tool.englishLabel
    }

    var shortMenuTitle: String {
        if primaryTitle.count <= 30 { return primaryTitle }
        return String(primaryTitle.prefix(27)) + "..."
    }

    var distinctProjectName: String? {
        guard let project = descriptor.projectName,
              project.lowercased() != primaryTitle.lowercased() else { return nil }
        return project
    }

    var redactedWorkingDirectory: String? {
        guard let workingDirectory, !workingDirectory.isEmpty else { return nil }
        let home = NSHomeDirectory()
        return home == "/" ? workingDirectory : workingDirectory.replacingOccurrences(of: home, with: "~")
    }

    var toolSystemImage: String {
        switch match.tool {
        case .gradle: "hammer"
        case .kotlinDaemon: "bolt.horizontal"
        case .mcp: "puzzlepiece.extension"
        case .node: "shippingbox"
        case .python: "terminal"
        default: "gearshape.2"
        }
    }

    var status: LocalizedStringKey {
        switch state {
        case .unknown: "Unknown"
        case .protected: "Protected"
        case .active: "In use"
        case .observing: "Observing"
        case .idle: "Idle"
        case .safeToClean: "Meets cleanup criteria"
        }
    }

    var idleDuration: Duration? {
        switch state {
        case .idle(let duration, _): duration
        case .safeToClean(let candidate): candidate.idleFor
        default: nil
        }
    }

    func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let haystacks = [
            primaryTitle,
            match.tool.rawValue,
            match.version,
            descriptor.parentName,
            descriptor.projectName,
            descriptor.commandSummary,
            String(id.pid)
        ].compactMap { $0?.lowercased() }
        return haystacks.contains { $0.contains(trimmed) }
    }
}

actor GuardianScanner {
    private var engine = Engine()
    private let source = LibprocSource()
    private let time = SystemTimeSource()
    private let historyStore = JSONLHistoryStore()
    private var latestCandidates: [ProcessIdentity: SafeCandidate] = [:]
    private var latestManualCandidates: [ProcessIdentity: SafeCandidate] = [:]
    private var latestMatches: [ProcessIdentity: ToolMatch] = [:]
    private var latestSnapshots: [ProcessIdentity: ProcessSnapshot] = [:]
    private var latestSnapshotList: [ProcessSnapshot] = []
    private var latestScanTime: TimeReading?

    func scan(settings: CoreSettings) async throws -> [GuardianProcess] {
        let registry = engine.registry
        let snapshots = try await source.snapshot(argvFor: registry.argvExecutableNames)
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
        var matchesByID: [ProcessIdentity: ToolMatch] = [:]
        let rows = snapshots.compactMap { process -> GuardianProcess? in
            guard let state = states[process.id], state != .unknown,
                  let (rule, match) = registry.match(process, in: tree, disabled: settings.disabledRules) else {
                return nil
            }
            matchesByID[process.id] = match
            let descriptor = ProcessDescriptor.describe(process, in: tree, match: match)
            return GuardianProcess(
                id: process.id,
                match: match,
                descriptor: descriptor,
                state: state,
                evidence: engine.latestEvidence[process.id] ?? [],
                canCleanVersion: rule.support.allowsCleanup(version: match.version),
                canCleanManually: latestManualCandidates[process.id] != nil,
                memoryBytes: process.physFootprint,
                listeningPorts: process.listeningPorts,
                inboundConnections: process.inboundConnections,
                establishedConnections: process.establishedConnections,
                workingDirectory: process.workingDirectory
            )
        }
        latestMatches = matchesByID
        return Self.foldingLaunchedChildren(rows, tree: tree).sorted(by: sortOrder)
    }

    /// A detect-only server and what it launched (`npm exec` wrapper → server → helper) show as one row:
    /// the topmost keeps its title, adds the children's memory, and takes an active child's state.
    /// Gradle and Kotlin rows are cleanup targets and never fold.
    private static func foldingLaunchedChildren(_ rows: [GuardianProcess], tree: ProcessTree) -> [GuardianProcess] {
        let detectOnly = Dictionary(
            rows.filter { !$0.cleanupTool }.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        func top(of pid: PID) -> PID {
            var current = pid
            for _ in 0..<32 {  // ppid chains are short; the bound only guards a corrupt snapshot.
                guard let parent = tree.processes[current]?.parentPID, parent != current,
                      detectOnly[parent] != nil else { break }
                current = parent
            }
            return current
        }
        var children: [PID: [GuardianProcess]] = [:]
        for row in detectOnly.values where top(of: row.id.pid) != row.id.pid {
            children[top(of: row.id.pid), default: []].append(row)
        }
        return rows.compactMap { row in
            guard !row.cleanupTool else { return row }
            guard top(of: row.id.pid) == row.id.pid else { return nil }
            guard let launched = children[row.id.pid] else { return row }
            var folded = row
            folded.memoryBytes = launched.reduce(row.memoryBytes) { $0 &+ $1.memoryBytes }
            folded.childCount = launched.count
            if !row.isActive, let active = launched.first(where: \.isActive) {
                folded.state = active.state
                folded.evidence = active.evidence
            }
            return folded
        }
    }

    func resetActivity() {
        engine.resetActivity()
        latestCandidates = [:]
        latestManualCandidates = [:]
    }

    func clean(
        identity: ProcessIdentity, settings: some SettingsSource
    ) async -> (result: CleanupResult, beforeSnapshots: [ProcessSnapshot]) {
        guard let candidate = latestCandidates[identity] ?? latestManualCandidates[identity] else {
            return (.skipped(identity, latestMatches[identity]?.tool ?? .gradle, .identityChanged), latestSnapshotList)
        }
        let executor = CleanupExecutor(
            source: source, terminator: SignalTerminator(), time: time, registry: engine.registry, ownPID: getpid()
        )
        let snapshotsBefore = latestSnapshotList
        let result = await executor.execute(
            candidate, baselines: latestSnapshots, baselineTime: latestScanTime, settings: settings
        )
        return (result, snapshotsBefore)
    }

    func cleanAllReady(
        settings: some SettingsSource, only identities: Set<ProcessIdentity>? = nil
    ) async -> (results: [CleanupResult], beforeSnapshots: [ProcessSnapshot]) {
        let candidates = latestCandidates.values.filter { identities?.contains($0.identity) ?? true }
        guard !candidates.isEmpty else { return ([], latestSnapshotList) }
        let executor = CleanupExecutor(
            source: source, terminator: SignalTerminator(), time: time, registry: engine.registry, ownPID: getpid()
        )
        let snapshotsBefore = latestSnapshotList
        let results = await executor.executeBatch(
            candidates, baselines: latestSnapshots, baselineTime: latestScanTime, settings: settings
        )
        return (results, snapshotsBefore)
    }

    func recordBatchCleanup(
        results: [CleanupResult], beforeSnapshots: [ProcessSnapshot], settings: CoreSettings
    ) async -> [CleanupHistoryEntry] {
        let recorder = CleanupRecorder(source: source, time: time, history: historyStore, registry: engine.registry)
        _ = await recorder.measureAndRecordBatch(
            results: results, beforeSnapshots: beforeSnapshots, settings: settings, measureDelay: .seconds(10)
        )
        return await loadHistory(limit: 50)
    }

    func loadHistory(limit: Int = 50) async -> [CleanupHistoryEntry] {
        (try? await historyStore.recent(limit: limit)) ?? []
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

enum ProcessFilter: String, CaseIterable, Identifiable {
    case all
    case ready
    case cleanup
    case detectOnly

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .ready: "Ready"
        case .cleanup: "Cleanup tools"
        case .detectOnly: "Detection only"
        }
    }

    func includes(_ process: GuardianProcess) -> Bool {
        switch self {
        case .all: true
        case .ready: process.ready
        case .cleanup: process.cleanupTool
        case .detectOnly: !process.cleanupTool
        }
    }
}

struct GuardianProcessList: View {
    let monitor: UnswapMonitor
    @Binding var selected: ProcessIdentity?
    @State private var armedIdentity: ProcessIdentity?
    @State private var searchText = ""
    @State private var filter: ProcessFilter = .all
    @State private var showInspector = true

    private var filteredRows: [GuardianProcess] {
        (monitor.processes ?? []).filter { filter.includes($0) && $0.matches(query: searchText) }
    }

    private var selectedProcess: GuardianProcess? {
        monitor.processes?.first { $0.id == selected }
    }

    private var selectedCanClean: Bool { selectedProcess?.canCleanManually ?? false }

    private var readyCount: Int {
        (monitor.processes ?? []).filter(\.ready).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if monitor.scanDelayed {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("Scan delayed")
                }
                .font(.caption)
                .foregroundStyle(.orange)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                Divider()
            }
            if monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil {
                GuardianCleanupBanner(
                    singleResult: monitor.lastCleanupResult,
                    batchSummary: monitor.lastBatchSummary
                ) { monitor.dismissCleanupResult() }
                Divider()
            }
            contentView
        }
        .searchable(text: $searchText, prompt: "Filter processes")
        .toolbar {
            if readyCount > 0 {
                ToolbarItem(placement: .automatic) {
                    if monitor.cleaningBatch {
                        StoppingIndicator()
                    } else {
                        Button("Clean ready (\(readyCount))") {
                            Task { await monitor.cleanAllReady() }
                        }
                        .disabled(!monitor.canClean)
                    }
                }
            }
            ToolbarItem(placement: .automatic) {
                Picker("Filter", selection: $filter) {
                    ForEach(ProcessFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Toggle Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Inspector")
            }
        }
        .inspector(isPresented: $showInspector) {
            GuardianInspectorPane(monitor: monitor, process: selectedProcess, armedIdentity: $armedIdentity)
                .inspectorColumnWidth(min: 260, ideal: 310, max: 380)
        }
        .onChange(of: selected) { _, newValue in
            armedIdentity = nil
            if newValue != nil { showInspector = true }
        }
        .onChange(of: selectedCanClean) { _, canClean in
            if !canClean { armedIdentity = nil }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if let rows = monitor.processes, !rows.isEmpty {
            if filteredRows.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List(filteredRows, selection: $selected) { process in
                    GuardianProcessRow(process: process).tag(process.id)
                }
            }
        } else {
            GuardianEmptyState(failed: monitor.processScanFailed, loaded: monitor.processes != nil)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

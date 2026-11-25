import Darwin
import Foundation
import SwiftUI
import UnswapCore
import UnswapSystem

struct GuardianProcess: Identifiable, Sendable {
    let id: ProcessIdentity
    let match: ToolMatch
    let descriptor: ProcessDescriptor
    let state: ProcessState
    let canCleanVersion: Bool
    let canCleanManually: Bool
    let memoryBytes: UInt64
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

    var evidence: [Evidence] {
        switch state {
        case .active(let evidence): evidence
        case .safeToClean(let candidate): candidate.evidence
        default: []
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
        return rows.sorted(by: sortOrder)
    }

    func clean(
        identity: ProcessIdentity, settings: CoreSettings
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

    func recordCleanup(
        result: CleanupResult, beforeSnapshots: [ProcessSnapshot], settings: CoreSettings
    ) async -> [CleanupHistoryEntry] {
        let recorder = CleanupRecorder(source: source, time: time, history: historyStore, registry: engine.registry)
        _ = await recorder.measureAndRecord(
            result: result, beforeSnapshots: beforeSnapshots, settings: settings, measureDelay: .seconds(10)
        )
        return await loadHistory(limit: 50)
    }

    func loadHistory(limit: Int = 50) async -> [CleanupHistoryEntry] {
        (try? await historyStore.recent(limit: limit)) ?? []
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

struct GuardianProcessRow: View {
    let process: GuardianProcess
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: process.toolSystemImage)
                .foregroundStyle(iconStyle)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                subtitleLine
            }
            Spacer(minLength: 8)
            Text(guardianBytes(process.memoryBytes))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var iconStyle: Color {
        if process.ready { return .green }
        if process.isActive { return .orange }
        return .secondary
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(verbatim: compact ? process.shortMenuTitle : process.primaryTitle)
                .fontWeight(.semibold)
                .lineLimit(1)
            if !compact, let port = process.listeningPorts.first {
                Text(verbatim: ":\(port)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var subtitleLine: some View {
        HStack(spacing: 4) {
            Text(process.match.tool.displayName)
            if let parent = process.descriptor.parentName {
                Text("·")
                Text(verbatim: parent)
            }
            if !compact, let project = process.distinctProjectName {
                Text("·")
                Text(verbatim: project)
            }
            Text("·")
            Text(process.status)
        }
        .foregroundStyle(.secondary)
        .font(.caption)
        .lineLimit(1)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let result = monitor.lastCleanupResult {
                cleanupBanner(result)
                Divider()
            }
            contentView
        }
        .searchable(text: $searchText, prompt: "Filter processes")
        .toolbar {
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

    private func cleanupBanner(_ result: CleanupResult) -> some View {
        HStack(spacing: 8) {
            Text(result.summaryText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Dismiss") {
                monitor.dismissCleanupResult()
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

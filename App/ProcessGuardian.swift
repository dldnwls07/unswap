import Foundation
import SwiftUI
import UnswapCore
import UnswapSystem

struct ProcessRevealRequest: Equatable {
    let id: ProcessIdentity
    let nonce = UUID()
}

struct GuardianProcess: Identifiable, Sendable {
    let id: ProcessIdentity
    let match: ToolMatch
    let descriptor: ProcessDescriptor
    let state: ProcessState
    /// Core-computed display verdict; list rows and inspector both render from this single source of truth.
    let judgment: ProcessJudgment
    let evidence: [Evidence]
    /// Core's cleanup support for the matched rule; the App never hard-codes which tools are cleanable.
    let support: ToolSupport
    let canCleanManually: Bool
    /// Includes folded child processes; see `GuardianScanner.foldingLaunchedChildren`.
    var memoryBytes: UInt64
    var childCount = 0
    /// This row plus its folded children; the CLI lists each one separately.
    var processCount: Int { childCount + 1 }
    let listeningPorts: [UInt16]
    let inboundConnections: Int
    let establishedConnections: Int
    let workingDirectory: String?
    /// Core's memory of the app that started this row's process and is gone now.
    let leftBehind: LeftBehind?

    nonisolated var cleanupTool: Bool { support != .detectOnly }

    nonisolated var ready: Bool {
        if case .safeToClean = state { return true }
        return false
    }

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
        return redactedHome(workingDirectory)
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

    var status: LocalizedStringKey { judgment.verdict.rowStatus }
    var statusTone: UnswapTone { judgment.verdict.tone }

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
            leftBehind?.launcher,
            descriptor.projectName,
            descriptor.commandSummary,
            String(id.pid),
            listeningPorts.map { ":\($0)" }.joined(separator: " ")
        ].compactMap { $0?.lowercased() }
        return haystacks.contains { $0.contains(trimmed) }
    }
}

enum ProcessFilter: String, CaseIterable, Identifiable {
    case all, ready, cleanup, detectOnly

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .ready: "Ready to clean"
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

enum ProcessSortOrder: String, CaseIterable, Identifiable {
    case readyFirst, highestMemory, name

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .readyFirst: "Ready first"
        case .highestMemory: "Highest memory"
        case .name: "Name"
        }
    }

    func sorted(_ rows: [GuardianProcess]) -> [GuardianProcess] {
        switch self {
        case .readyFirst:
            rows.sorted { lhs, rhs in
                if lhs.ready != rhs.ready { return lhs.ready }
                if lhs.cleanupTool != rhs.cleanupTool { return lhs.cleanupTool }
                if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
                return lhs.id.pid < rhs.id.pid
            }
        case .highestMemory:
            rows.sorted { lhs, rhs in
                if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
                let order = lhs.primaryTitle.localizedStandardCompare(rhs.primaryTitle)
                return order == .orderedSame ? lhs.id.pid < rhs.id.pid : order == .orderedAscending
            }
        case .name:
            rows.sorted { lhs, rhs in
                let order = lhs.primaryTitle.localizedStandardCompare(rhs.primaryTitle)
                if order != .orderedSame { return order == .orderedAscending }
                if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
                return lhs.id.pid < rhs.id.pid
            }
        }
    }
}

struct GuardianProcessList: View {
    let monitor: UnswapMonitor
    @Binding var selected: ProcessIdentity?
    @Binding var revealRequest: ProcessRevealRequest?
    @Binding var showInspector: Bool
    @State private var armedIdentity: ProcessIdentity?
    @State private var confirmingBatchIDs: Set<ProcessIdentity>?
    @State private var searchText = ""
    @State private var filter: ProcessFilter = .all
    @State private var sortOrder: ProcessSortOrder = .readyFirst

    private var filteredRows: [GuardianProcess] {
        let matched = (monitor.processes ?? []).filter { filter.includes($0) && $0.matches(query: searchText) }
        return sortOrder.sorted(matched)
    }

    private var selectedProcess: GuardianProcess? {
        monitor.processes?.first { $0.id == selected }
    }

    private var selectedCanClean: Bool { selectedProcess?.canCleanManually ?? false }

    private var readyProcesses: [GuardianProcess] { monitor.readyProcesses }
    private var readyCount: Int { readyProcesses.count }

    var body: some View {
        let visible = filteredRows
        let ready = readyProcesses
        let confirmingTargets = confirmingBatchIDs.map { ids in ready.filter { ids.contains($0.id) } } ?? []
        VStack(alignment: .leading, spacing: 0) {
            if monitor.isPaused {
                banner {
                    PausedScanBanner { monitor.setPaused(false) }.padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            if monitor.scanDelayed { banner { ScanDelayedBanner() } }
            if !confirmingTargets.isEmpty, monitor.canClean {
                banner {
                    BatchCleanConfirmBanner(
                        targets: confirmingTargets,
                        compact: false,
                        confirmAccessibilityID: UnswapAccessibilityID.processesCleanReadyConfirm,
                        cancelAccessibilityID: UnswapAccessibilityID.processesCleanReadyCancel,
                        onConfirm: {
                            let targetIDs = Set(confirmingTargets.map(\.id))
                            confirmingBatchIDs = nil
                            Task { await monitor.cleanAllReady(only: targetIDs) }
                        },
                        onCancel: { confirmingBatchIDs = nil }
                    )
                }
            }
            if monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil {
                banner {
                    GuardianCleanupBanner(
                        singleResult: monitor.lastCleanupResult,
                        batchSummary: monitor.lastBatchSummary,
                        dismissAccessibilityID: UnswapAccessibilityID.processesCleanupDismiss
                    ) { monitor.dismissCleanupResult() }
                }
            }
            contentView(visible: visible)
                .motionStateAnimation(value: monitor.processes != nil)
        }
        .motionSpringAnimation(value: monitor.isPaused)
        .motionSpringAnimation(value: monitor.scanDelayed)
        .motionSpringAnimation(value: confirmingBatchIDs != nil)
        .motionSpringAnimation(value: monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil)
        .searchable(text: $searchText, prompt: "Name, project, PID or port")
        .toolbar {
            if readyCount > 0 {
                ToolbarItem(placement: .automatic) {
                    if monitor.cleaningBatch {
                        StoppingIndicator()
                    } else {
                        Button("Clean ready (\(readyCount))") {
                            armedIdentity = nil
                            confirmingBatchIDs = Set(ready.map(\.id))
                        }
                        .disabled(!monitor.canClean || confirmingBatchIDs != nil)
                        .accessibilityIdentifier(UnswapAccessibilityID.processesCleanReady)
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
                .accessibilityIdentifier(UnswapAccessibilityID.processesFilter)
            }
            ToolbarItem(placement: .automatic) {
                Picker("Sort", selection: $sortOrder) {
                    ForEach(ProcessSortOrder.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(UnswapAccessibilityID.processesSort)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Toggle Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Inspector (⌥⌘I)")
                .accessibilityIdentifier(UnswapAccessibilityID.processesToggleInspector)
            }
        }
        .inspector(isPresented: $showInspector) {
            GuardianInspectorPane(monitor: monitor, process: selectedProcess, armedIdentity: $armedIdentity)
                .inspectorColumnWidth(min: 260, ideal: 310, max: 380)
        }
        .onAppear {
            if !applyRevealRequest() {
                syncSelection()
            }
        }
        .onChange(of: revealRequest) { _, _ in applyRevealRequest() }
        .onChange(of: monitor.processes?.map(\.id)) { _, _ in
            if !applyRevealRequest() {
                syncSelection()
            }
        }
        .onChange(of: filter) { _, _ in syncSelection() }
        .onChange(of: searchText) { _, _ in syncSelection() }
        .onChange(of: selected) { _, _ in armedIdentity = nil }
        .onChange(of: selectedCanClean) { _, canClean in
            if !canClean { armedIdentity = nil }
        }
        .onChange(of: armedIdentity) { _, newValue in
            if newValue != nil { confirmingBatchIDs = nil }
        }
        .onChange(of: readyProcesses.map(\.id)) { _, ids in
            if let pending = confirmingBatchIDs, pending.isDisjoint(with: ids) {
                confirmingBatchIDs = nil
            }
        }
        .onChange(of: monitor.canClean) { _, allowed in
            if !allowed { confirmingBatchIDs = nil }
        }
    }

    private func banner<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content(); Divider() }.motionBannerTransition()
    }

    @discardableResult
    private func applyRevealRequest() -> Bool {
        guard let request = revealRequest, let rows = monitor.processes else { return false }
        revealRequest = nil
        guard let target = rows.first(where: { $0.id == request.id }) else { return false }
        if !filter.includes(target) {
            filter = .all
        }
        if !target.matches(query: searchText) {
            searchText = ""
        }
        selected = target.id
        armedIdentity = nil
        showInspector = true
        return true
    }

    private func syncSelection() {
        let visible = filteredRows
        if let selected, visible.contains(where: { $0.id == selected }) {
            return
        }
        armedIdentity = nil
        selected = visible.first?.id
    }

    @ViewBuilder
    private var emptyFilteredView: some View {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView {
                Label("No matching processes", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No development processes match the current filter.")
            } actions: {
                if filter != .all {
                    Button("Show All") { filter = .all }
                }
            }
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    @ViewBuilder
    private func contentView(visible: [GuardianProcess]) -> some View {
        if let rows = monitor.processes, !rows.isEmpty {
            if visible.isEmpty {
                emptyFilteredView
            } else {
                List(visible, selection: $selected) { process in
                    GuardianProcessRow(process: process)
                        .tag(process.id)
                        .contextMenu {
                            ProcessRowContextMenu(monitor: monitor, process: process)
                        }
                }
            }
        } else {
            GuardianEmptyState(
                failed: monitor.processScanFailed,
                loaded: monitor.processes != nil,
                isPaused: monitor.isPaused
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

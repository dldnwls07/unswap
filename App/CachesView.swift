import AppKit
import SwiftUI
import UnswapCore
import UnswapSystem

/// Shows allow-listed developer caches with clear safety verdicts, inspection details, and Trash-first cleanup.
struct CachesView: View {
    let monitor: UnswapMonitor
    let onOpenProcesses: () -> Void
    @Binding var showInspector: Bool
    @State private var selectedCacheID: String?
    @State private var armedCacheID: String?
    @State private var searchText = ""
    @State private var filter: CacheFilter = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var filteredEntries: [CacheEntryStatus] {
        let removed = monitor.cacheMonitor.pendingRemovedCacheIDs
        return (monitor.cacheMonitor.caches ?? []).filter {
            !removed.contains($0.id) && filter.includes($0) && $0.matches(query: searchText)
        }
    }

    var body: some View {
        let visible = filteredEntries
        let selectedEntry = visible.first { $0.id == selectedCacheID }
        VStack(alignment: .leading, spacing: 0) {
            if let outcome = monitor.cacheMonitor.lastCacheOutcome {
                VStack(spacing: 0) {
                    outcomeBanner(outcome)
                    Divider()
                }
                .motionBannerTransition()
            }
            if !visible.isEmpty {
                summaryHeader(for: visible)
                Divider()
            }
            contentView(visible: visible)
                .motionStateAnimation(value: monitor.cacheMonitor.caches != nil)
        }
        .motionSpringAnimation(value: monitor.cacheMonitor.lastCacheOutcome != nil)
        .searchable(text: $searchText, prompt: "Filter caches")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("Filter", selection: $filter) {
                    ForEach(CacheFilter.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(UnswapAccessibilityID.cachesFilter)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    armedCacheID = nil
                    monitor.cacheMonitor.refreshCaches()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .symbolEffect(
                            .rotate, options: .repeating,
                            isActive: monitor.cacheMonitor.isRefreshingCaches && !reduceMotion
                        )
                        .opacity(monitor.cacheMonitor.isRefreshingCaches ? 0.55 : 1)
                        .motionStateAnimation(value: monitor.cacheMonitor.isRefreshingCaches)
                }
                .disabled(monitor.cacheMonitor.isRefreshingCaches)
                .help("Refresh (⌘R)")
                .accessibilityIdentifier(UnswapAccessibilityID.cachesRefresh)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Toggle Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Inspector (⌥⌘I)")
                .accessibilityIdentifier(UnswapAccessibilityID.cachesToggleInspector)
            }
        }
        .inspector(isPresented: $showInspector) {
            CacheInspectorPane(
                monitor: monitor,
                entry: selectedEntry,
                armedCacheID: $armedCacheID,
                onOpenProcesses: onOpenProcesses
            )
            .inspectorColumnWidth(min: 260, ideal: 300, max: 360)
        }
        .onAppear {
            monitor.cacheMonitor.refreshCaches(ifOlderThan: .seconds(60))
            syncSelection()
        }
        .onChange(of: monitor.cacheMonitor.caches) { _, _ in syncSelection() }
        .onChange(of: monitor.cacheMonitor.pendingRemovedCacheIDs) { _, _ in syncSelection() }
        .onChange(of: filter) { _, _ in syncSelection() }
        .onChange(of: searchText) { _, _ in syncSelection() }
        .onChange(of: selectedCacheID) { _, _ in armedCacheID = nil }
        .onChange(of: selectedEntry?.canClean) { _, canClean in
            if canClean != true { armedCacheID = nil }
        }
    }

    @ViewBuilder
    private func contentView(visible: [CacheEntryStatus]) -> some View {
        if let entries = monitor.cacheMonitor.caches {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label("No developer caches found", systemImage: "internaldrive")
                } description: {
                    Text("Allow-listed developer caches present on this Mac will appear here.")
                } actions: {
                    Button("Refresh") {
                        monitor.cacheMonitor.refreshCaches()
                    }
                    .disabled(monitor.cacheMonitor.isRefreshingCaches)
                    .accessibilityIdentifier(UnswapAccessibilityID.cachesEmptyRefresh)
                }
            } else if visible.isEmpty {
                emptyFilteredView
            } else {
                List(visible, selection: $selectedCacheID) { entry in
                    let isCleaning = monitor.cacheMonitor.cleaningCacheID == entry.id
                    CacheEntryRow(entry: entry, isCleaning: isCleaning)
                        .tag(entry.id)
                        .disabled(isCleaning)
                        .contextMenu {
                            Button("Show in Finder") {
                                if FileManager.default.fileExists(atPath: entry.fullPath) {
                                    NSWorkspace.shared.activateFileViewerSelecting(
                                        [URL(fileURLWithPath: entry.fullPath)]
                                    )
                                } else {
                                    monitor.cacheMonitor.refreshCaches()
                                }
                            }
                            Button("Copy Path") {
                                let pasteboard = NSPasteboard.general
                                pasteboard.clearContents()
                                pasteboard.setString(entry.fullPath, forType: .string)
                            }
                        }
                }
            }
        } else {
            CacheListSkeleton()
        }
    }

    @ViewBuilder
    private var emptyFilteredView: some View {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView {
                Label("No matching caches", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No developer caches match the current filter.")
            } actions: {
                if filter != .all {
                    Button("Show All") { filter = .all }
                }
            }
        } else {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private func summaryHeader(for entries: [CacheEntryStatus]) -> some View {
        let totalBytes = entries.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }
        let safeBytes = entries.filter { $0.verdict == .safe }.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }
        let cautionCount = entries.count { $0.verdict == .caution }
        let blockedCount = entries.count { $0.verdict == .blocked }
        return VStack(alignment: .leading, spacing: 3) {
            summaryMetricsView(
                count: entries.count,
                totalText: cacheBytes(totalBytes),
                safeText: cacheBytes(safeBytes),
                cautionCount: cautionCount,
                blockedCount: blockedCount
            )
            Text("Only regenerable developer caches are listed. Items move to Trash so they can be restored.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func summaryMetricsView(
        count: Int, totalText: String, safeText: String, cautionCount: Int, blockedCount: Int
    ) -> some View {
        let countSummary = Text("^[\(count) cache](inflect: true) · \(totalText)")
            .font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1)
        let safeSummary = Text("\(safeText) safe to delete")
            .font(.subheadline).foregroundStyle(CacheVerdict.safe.tint).monospacedDigit().lineLimit(1)
        let dot = Text(verbatim: "·").font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
        let counts = secondarySummaryCounts(cautionCount: cautionCount, blockedCount: blockedCount, dot: dot)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                countSummary
                dot
                safeSummary
                if cautionCount > 0 || blockedCount > 0 { dot }
                counts
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 2) {
                countSummary
                HStack(spacing: 6) {
                    safeSummary
                    if cautionCount > 0 || blockedCount > 0 { dot }
                    counts
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            VStack(alignment: .leading, spacing: 2) {
                countSummary
                safeSummary
                if cautionCount > 0 || blockedCount > 0 {
                    HStack(spacing: 6) { counts }
                }
            }
        }
    }

    @ViewBuilder
    private func secondarySummaryCounts(cautionCount: Int, blockedCount: Int, dot: some View) -> some View {
        if cautionCount > 0 {
            Text("\(cautionCount) caution")
                .font(.subheadline).foregroundStyle(UnswapTone.caution.color).monospacedDigit().lineLimit(1)
        }
        if cautionCount > 0 && blockedCount > 0 { dot }
        if blockedCount > 0 {
            Text("\(blockedCount) blocked")
                .font(.subheadline).foregroundStyle(UnswapTone.critical.color).monospacedDigit().lineLimit(1)
        }
    }
}

private extension CachesView {
    func outcomeBanner(_ outcome: CacheCleanupOutcome) -> some View {
        let tone = outcomeTone(for: outcome)
        return HStack(spacing: 8) {
            Label(outcomeMessage(for: outcome), systemImage: outcomeSymbol(for: tone))
                .font(.caption)
                .foregroundStyle(tone.color)
            Spacer()
            if case .cleaned(_, let trashed) = outcome, trashed {
                Button("Open Trash") {
                    if let trashURL = try? FileManager.default.url(
                        for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false
                    ) {
                        NSWorkspace.shared.open(trashURL)
                    }
                }
                .buttonStyle(.link)
                .font(.caption)
                .accessibilityIdentifier(UnswapAccessibilityID.cachesOpenTrash)
            }
            Button("Dismiss") {
                monitor.cacheMonitor.dismissCacheOutcome()
            }
            .buttonStyle(PressScaleButtonStyle())
            .font(.caption)
            .accessibilityIdentifier(UnswapAccessibilityID.cachesOutcomeDismiss)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(tone.calloutFill)
    }

    func syncSelection() {
        let visible = filteredEntries
        if let selectedCacheID, visible.contains(where: { $0.id == selectedCacheID }) {
            return
        }
        armedCacheID = nil
        selectedCacheID = visible.first?.id
    }

    func outcomeTone(for outcome: CacheCleanupOutcome) -> UnswapTone {
        switch outcome {
        case .cleaned: .safe
        case .refused, .wouldClean: .caution
        case .failed: .critical
        }
    }

    func outcomeSymbol(for tone: UnswapTone) -> String {
        switch tone {
        case .safe: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "xmark.circle.fill"
        default: "info.circle"
        }
    }

    func outcomeMessage(for outcome: CacheCleanupOutcome) -> LocalizedStringKey {
        switch outcome {
        case .cleaned(let root, let trashed):
            let title = String(localized: root.guide.title)
            if let bytes = monitor.cacheMonitor.lastCleanedSizeBytes {
                let sizeText = cacheBytes(bytes)
                return trashed
                    ? "Moved \(title) (\(sizeText)) to Trash. Empty the Trash to free the space."
                    : "Removed \(title) (\(sizeText))."
            }
            return trashed ? "Moved \(title) to Trash. Empty the Trash to free the space." : "Removed \(title)."
        case .refused(let reason):
            return reason.displayMessage
        case .failed:
            return "Failed to clean cache."
        case .wouldClean:
            return "Eligible for cleanup"
        }
    }
}

private struct CacheEntryRow: View {
    let entry: CacheEntryStatus
    var isCleaning = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.guide.symbolName)
                .foregroundStyle(entry.verdict.tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(entry.guide.title)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if isCleaning {
                        ProgressView().controlSize(.mini)
                    }
                    Text(verbatim: cacheBytes(entry.sizeBytes))
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                subtitleLine
                Text(verbatim: entry.displayPath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 3)
        .opacity(isCleaning ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }

    private var subtitleLine: some View {
        HStack(spacing: 6) {
            if isCleaning {
                StatusPill("Moving to Trash…", tone: .caution, compact: true)
            } else {
                StatusPill(entry.verdict.badgeTitle, tone: entry.verdict.tone, compact: true)
            }
            Text(secondaryNote)
                .font(.caption)
                .foregroundStyle(entry.verdict == .blocked ? UnswapTone.critical.color : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            if let modified = entry.lastModifiedAt {
                Text(verbatim: "·")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Text(modified, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var secondaryNote: LocalizedStringKey {
        if let reason = entry.refusalReason {
            return reason.shortReason
        }
        return entry.root.recoveryMode.shortLabel
    }
}

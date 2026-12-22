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
    @State private var confirmingBatchCacheIDs: Set<String>?
    @State private var searchText = ""
    @State private var filter: CacheFilter = .all
    @State private var sortOrder: CacheSortOrder = .largest
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeEntries: [CacheEntryStatus] {
        let removed = monitor.cacheMonitor.pendingRemovedCacheIDs
        return (monitor.cacheMonitor.caches ?? []).filter { !removed.contains($0.id) }
    }

    private var safeCleanable: [CacheEntryStatus] {
        activeEntries.filter { $0.canClean && $0.root.safetyLevel == .safe }
    }

    private var filteredEntries: [CacheEntryStatus] {
        let matched = activeEntries.filter { filter.includes($0) && $0.matches(query: searchText) }
        return sortOrder.sorted(matched)
    }

    var body: some View {
        let visible = filteredEntries
        let safe = safeCleanable
        let confirmingTargets = confirmingBatchCacheIDs.map { ids in safe.filter { ids.contains($0.id) } } ?? []
        let selectedEntry = visible.first { $0.id == selectedCacheID }
        let hasBanner = monitor.cacheMonitor.lastCacheOutcome != nil
            || monitor.cacheMonitor.lastBatchCacheSummary != nil
        VStack(alignment: .leading, spacing: 0) {
            if !confirmingTargets.isEmpty, !monitor.cacheMonitor.isCleaningCaches {
                VStack(spacing: 0) {
                    BatchCacheConfirmBanner(
                        targets: confirmingTargets,
                        onConfirm: {
                            let targetIDs = Set(confirmingTargets.map(\.id))
                            confirmingBatchCacheIDs = nil
                            Task { await monitor.cacheMonitor.cleanSafeCaches(ids: targetIDs) }
                        },
                        onCancel: { confirmingBatchCacheIDs = nil }
                    )
                    Divider()
                }
                .motionBannerTransition()
            }
            if hasBanner {
                VStack(spacing: 0) { outcomeBanner(); Divider() }.motionBannerTransition()
            }
            if !visible.isEmpty { summaryHeader(for: visible); Divider() }
            contentView(visible: visible).motionStateAnimation(value: monitor.cacheMonitor.caches != nil)
        }
        .motionSpringAnimation(value: hasBanner)
        .motionSpringAnimation(value: !confirmingTargets.isEmpty)
        .searchable(text: $searchText, prompt: "Filter caches")
        .toolbar {
            if !safe.isEmpty || monitor.cacheMonitor.cleaningBatchCaches {
                ToolbarItem(placement: .automatic) {
                    if monitor.cacheMonitor.cleaningBatchCaches {
                        StoppingIndicator()
                    } else {
                        Button("Clean safe (\(safe.count))") {
                            armedCacheID = nil
                            confirmingBatchCacheIDs = Set(safe.map(\.id))
                        }
                        .disabled(monitor.cacheMonitor.isCleaningCaches || confirmingBatchCacheIDs != nil)
                        .accessibilityIdentifier(UnswapAccessibilityID.cachesCleanSafe)
                    }
                }
            }
            ToolbarItem(placement: .automatic) {
                Picker("Filter", selection: $filter) {
                    ForEach(CacheFilter.allCases) { option in Text(option.title).tag(option) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(UnswapAccessibilityID.cachesFilter)
            }
            ToolbarItem(placement: .automatic) {
                Picker("Sort", selection: $sortOrder) {
                    ForEach(CacheSortOrder.allCases) { option in Text(option.title).tag(option) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(UnswapAccessibilityID.cachesSort)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    armedCacheID = nil
                    confirmingBatchCacheIDs = nil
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
                .disabled(monitor.cacheMonitor.isRefreshingCaches || monitor.cacheMonitor.isCleaningCaches)
                .help("Refresh (⌘R)")
                .accessibilityIdentifier(UnswapAccessibilityID.cachesRefresh)
            }
            ToolbarItem(placement: .automatic) {
                Button { showInspector.toggle() } label: { Label("Toggle Inspector", systemImage: "sidebar.right") }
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
        .onChange(of: selectedEntry?.canClean) { _, canClean in if canClean != true { armedCacheID = nil } }
        .onChange(of: armedCacheID) { _, newValue in if newValue != nil { confirmingBatchCacheIDs = nil } }
        .onChange(of: safeCleanable.map(\.id)) { _, ids in
            if let pending = confirmingBatchCacheIDs, pending.isDisjoint(with: ids) { confirmingBatchCacheIDs = nil }
        }
        .onChange(of: monitor.cacheMonitor.isCleaningCaches) { _, cleaning in
            if cleaning { confirmingBatchCacheIDs = nil }
        }
    }
}

private extension CachesView {
    @ViewBuilder
    func contentView(visible: [CacheEntryStatus]) -> some View {
        if let entries = monitor.cacheMonitor.caches {
            let removed = monitor.cacheMonitor.pendingRemovedCacheIDs
            let hasActiveEntries = removed.isEmpty ? !entries.isEmpty : entries.contains { !removed.contains($0.id) }
            if !hasActiveEntries {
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
                    CacheEntryRow(entry: entry, isCleaning: isCleaning, growth: monitor.cacheMonitor.growth[entry.id])
                        .tag(entry.id)
                        .disabled(monitor.cacheMonitor.isCleaningCaches)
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
    struct OutcomeBannerInfo {
        let tone: UnswapTone
        let message: LocalizedStringKey
        let showTrash: Bool
    }

    @ViewBuilder
    func outcomeBanner() -> some View {
        let bannerInfo: OutcomeBannerInfo? = {
            if let summary = monitor.cacheMonitor.lastBatchCacheSummary {
                return OutcomeBannerInfo(
                    tone: summary.tone,
                    message: summary.summaryText,
                    showTrash: summary.movedCount > 0 && summary.trashedAny
                )
            }
            if let outcome = monitor.cacheMonitor.lastCacheOutcome {
                let trashed: Bool = if case .cleaned(_, let wasTrashed) = outcome { wasTrashed } else { false }
                let message = outcome.displayMessage(cleanedBytes: monitor.cacheMonitor.lastCleanedSizeBytes)
                return OutcomeBannerInfo(tone: outcome.tone, message: message, showTrash: trashed)
            }
            return nil
        }()
        if let info = bannerInfo {
            HStack(spacing: 8) {
                Label(info.message, systemImage: info.tone.outcomeSymbolName)
                    .font(.caption)
                    .foregroundStyle(info.tone.color)
                Spacer()
                if info.showTrash {
                    Button("Open Trash") {
                        if let trashURL = try? FileManager.default.url(
                            for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false
                        ) { NSWorkspace.shared.open(trashURL) }
                    }
                    .buttonStyle(.link).font(.caption)
                    .accessibilityIdentifier(UnswapAccessibilityID.cachesOpenTrash)
                }
                Button("Dismiss") { monitor.cacheMonitor.dismissCacheOutcome() }
                    .buttonStyle(PressScaleButtonStyle()).font(.caption)
                    .accessibilityIdentifier(UnswapAccessibilityID.cachesOutcomeDismiss)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(info.tone.calloutFill)
        }
    }

    func syncSelection() {
        let visible = filteredEntries
        if let selectedCacheID, visible.contains(where: { $0.id == selectedCacheID }) { return }
        armedCacheID = nil
        selectedCacheID = visible.first?.id
    }
}

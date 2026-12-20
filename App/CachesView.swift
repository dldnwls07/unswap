import AppKit
import SwiftUI
import UnswapCore
import UnswapSystem

/// Shows allow-listed developer caches with clear safety verdicts, inspection details, and Trash-first cleanup.
struct CachesView: View {
    let monitor: UnswapMonitor
    let onOpenProcesses: () -> Void
    @State private var selectedCacheID: String?
    @State private var armedCacheID: String?
    @State private var searchText = ""
    @State private var filter: CacheFilter = .all
    @State private var showInspector = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private var filteredEntries: [CacheEntryStatus] {
        (monitor.cacheMonitor.caches ?? []).filter { filter.includes($0) && $0.matches(query: searchText) }
    }

    private var selectedEntry: CacheEntryStatus? {
        filteredEntries.first { $0.id == selectedCacheID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let outcome = monitor.cacheMonitor.lastCacheOutcome {
                VStack(spacing: 0) {
                    outcomeBanner(outcome)
                    Divider()
                }
                .motionBannerTransition()
            }
            if let entries = monitor.cacheMonitor.caches, !entries.isEmpty {
                summaryHeader(for: entries)
                Divider()
            }
            contentView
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
                .help("Refresh")
                .accessibilityIdentifier(UnswapAccessibilityID.cachesRefresh)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    showInspector.toggle()
                } label: {
                    Label("Toggle Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Inspector")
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
        .onChange(of: filter) { _, _ in syncSelection() }
        .onChange(of: searchText) { _, _ in syncSelection() }
        .onChange(of: selectedCacheID) { _, newValue in
            armedCacheID = nil
            if newValue != nil { showInspector = true }
        }
        .onChange(of: selectedEntry?.canClean) { _, canClean in
            if canClean != true { armedCacheID = nil }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        if let entries = monitor.cacheMonitor.caches {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No developer caches found",
                    systemImage: "internaldrive",
                    description: Text("Allow-listed developer caches present on this Mac will appear here.")
                )
            } else if filteredEntries.isEmpty {
                emptyFilteredView
            } else {
                List(filteredEntries, selection: $selectedCacheID) { entry in
                    CacheEntryRow(entry: entry)
                        .tag(entry.id)
                        .contextMenu {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.fullPath)])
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
        let totalText = Self.sizeFormatter.string(fromByteCount: Int64(clamping: totalBytes))
        let safeText = Self.sizeFormatter.string(fromByteCount: Int64(clamping: safeBytes))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text("\(entries.count) caches · \(totalText)")
                    .font(.subheadline.weight(.semibold))
                    .rollingNumber(trigger: "\(entries.count)-\(totalBytes)")
                Text(verbatim: "·")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("\(safeText) safe to delete")
                    .font(.subheadline)
                    .foregroundStyle(CacheVerdict.safe.tint)
                    .rollingNumber(value: safeBytes)
                Spacer()
            }
            Text("Only regenerable developer caches are listed. Items move to Trash so they can be restored.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func outcomeBanner(_ outcome: CacheCleanupOutcome) -> some View {
        HStack(spacing: 8) {
            Text(outcomeMessage(for: outcome))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Dismiss") {
                monitor.cacheMonitor.dismissCacheOutcome()
            }
            .buttonStyle(PressScaleButtonStyle())
            .font(.caption)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func syncSelection() {
        let visible = filteredEntries
        if let selectedCacheID, visible.contains(where: { $0.id == selectedCacheID }) {
            return
        }
        armedCacheID = nil
        selectedCacheID = visible.first?.id
    }

    private func outcomeMessage(for outcome: CacheCleanupOutcome) -> LocalizedStringKey {
        switch outcome {
        case .cleaned(let root, let trashed):
            let title = String(localized: root.guide.title)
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

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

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
                    Text(verbatim: Self.sizeFormatter.string(fromByteCount: Int64(clamping: entry.sizeBytes)))
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                        .rollingNumber(value: entry.sizeBytes)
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
        .accessibilityElement(children: .combine)
    }

    private var subtitleLine: some View {
        HStack(spacing: 6) {
            StatusPill(entry.verdict.badgeTitle, tone: entry.verdict.tone, compact: true)
            Text(secondaryNote)
                .font(.caption)
                .foregroundStyle(entry.verdict == .blocked ? CacheVerdict.caution.tint : .secondary)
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

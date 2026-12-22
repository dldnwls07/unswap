import AppKit
import SwiftUI
import UnswapCore
import UnswapSystem

struct CacheInspectorPane: View {
    let monitor: UnswapMonitor
    let entry: CacheEntryStatus?
    @Binding var armedCacheID: String?
    let onOpenProcesses: () -> Void
    @Namespace private var actionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let countFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    private static let largeCacheThresholdBytes: UInt64 = 1_000_000_000

    var body: some View {
        if let entry {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(for: entry)
                    verdictCallout(for: entry)
                    Divider()
                    impactSection(for: entry)
                    Divider()
                    safetyChecksSection(for: entry)
                    Divider()
                    metadataSection(for: entry)
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    actionsSection(for: entry)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
                .background(.bar)
            }
        } else {
            ContentUnavailableView(
                "No Cache Selected",
                systemImage: "internaldrive",
                description: Text("Select a cache to see what it contains and whether it is safe to delete.")
            )
        }
    }

    private func header(for entry: CacheEntryStatus) -> some View {
        let badge = StatusPill(
            entry.verdict.badgeTitle,
            systemImage: entry.verdict.symbolName,
            tone: entry.verdict.tone,
            compact: false
        )
        .motionStateAnimation(value: entry.verdict)

        let metrics = HStack(spacing: 6) {
            Text(verbatim: cacheBytes(entry.sizeBytes))
                .monospacedDigit()
            Text(verbatim: "·")
                .accessibilityHidden(true)
            Text("^[\(entry.fileCount) file](inflect: true)")
                .monospacedDigit()
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: entry.guide.symbolName)
                    .foregroundStyle(entry.verdict.tint)
                    .morphSymbol()
                    .motionStateAnimation(value: entry.verdict)
                    .accessibilityHidden(true)
                Text(entry.guide.title)
                    .font(.headline)
                    .lineLimit(2)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    badge
                    Text(verbatim: "·")
                        .accessibilityHidden(true)
                    metrics
                }
                VStack(alignment: .leading, spacing: 4) {
                    badge
                    metrics
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func verdictCallout(for entry: CacheEntryStatus) -> some View {
        let verdict = entry.verdict
        let recency = entry.usageRecency()
        let notice = recencyOrSizeNotice(for: entry, recency: recency)
        return VerdictCallout(tone: verdict.tone, accessibilityID: UnswapAccessibilityID.cacheInspectorVerdict) {
            Label(headline(for: entry, recency: recency, hasNotice: notice != nil), systemImage: verdict.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(verdict.tint)
                .morphSymbol()
            Text(verdictDescription(for: entry))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(
                        recency == .stale ? CacheVerdict.safe.tint : CacheVerdict.caution.tint
                    )
            }
        }
        .motionStateAnimation(value: verdict)
    }

    private func impactSection(for entry: CacheEntryStatus) -> some View {
        let guide = entry.guide
        return VStack(alignment: .leading, spacing: 10) {
            InspectorItem(
                title: "What is inside",
                body: Text(guide.summary),
                symbol: "doc.text",
                tint: .secondary
            )
            InspectorItem(
                title: "Stays untouched",
                body: Text(guide.whatStaysSafe),
                symbol: "checkmark.circle",
                tint: CacheVerdict.safe.tint
            )
            InspectorItem(
                title: "After deleting",
                body: Text(guide.afterDeleting),
                symbol: entry.root.safetyLevel == .caution ? "exclamationmark.circle" : "arrow.clockwise",
                tint: entry.root.safetyLevel == .caution ? CacheVerdict.caution.tint : .secondary
            )
            InspectorItem(
                title: "Trash recovery",
                body: Text("Moved to macOS Trash instead of permanent deletion, so you can restore it anytime."),
                symbol: "trash",
                tint: .secondary
            )
        }
    }

    /// Shows Core's check outcomes in its order: checks after the one that failed never ran.
    private func safetyChecksSection(for entry: CacheEntryStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Safety checks")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(CacheSafetyCheck.allCases.filter { $0 != .ownerAbsent || entry.root.owner != nil },
                    id: \.self) { check in
                safetyCheckRow(check, outcome: check.outcome(for: entry.refusalReason), refusal: entry.refusalReason)
            }
        }
    }

    private func safetyCheckRow(
        _ check: CacheSafetyCheck, outcome: CacheCheckOutcome, refusal: CacheRefusalReason?
    ) -> some View {
        let title: LocalizedStringKey = switch outcome {
        case .passed: check.passedTitle
        case .failed: check == .notSensitive
            ? "Blocked: protected user or credential path" : refusal?.displayMessage ?? check.passedTitle
        case .notChecked: check.notCheckedTitle
        }
        let symbol = switch outcome {
        case .passed: "checkmark"
        case .failed: "xmark"
        case .notChecked: "minus"
        }
        return Label(title, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(outcome == .failed ? UnswapTone.critical.color
                : outcome == .passed ? Color.primary : Color.secondary)
            .morphSymbol()
            .motionStateAnimation(value: outcome)
    }
}

private extension CacheInspectorPane {
    func metadataSection(for entry: CacheEntryStatus) -> some View {
        let formattedCount = Self.countFormatter.string(from: NSNumber(value: entry.fileCount))
            ?? "\(entry.fileCount)"
        return VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Category") { Text(entry.root.category.displayName) }
            PartialDownloadSourceRow(sources: entry.partialDownloadSources)
            CacheGrowthRow(growth: monitor.cacheMonitor.growth[entry.id])
            LabeledContent("Last modified") {
                lastModifiedText(for: entry)
            }
            LabeledContent("Files") {
                Text(verbatim: formattedCount)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Path").font(.caption).foregroundStyle(.secondary)
                Text(verbatim: entry.displayPath)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.subheadline)
    }

    func actionsSection(for entry: CacheEntryStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Show in Finder", systemImage: "folder") {
                if FileManager.default.fileExists(atPath: entry.fullPath) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.fullPath)])
                } else {
                    monitor.cacheMonitor.refreshCaches()
                }
            }
            .unswapControlButtonStyle()
            .accessibilityIdentifier(UnswapAccessibilityID.cacheInspectorShowInFinder)
            if monitor.cacheMonitor.cleaningCacheID == entry.id {
                StoppingIndicator().motionActionTransition()
            } else if entry.canClean {
                trashActionControls(for: entry)
            } else if case .ownerActive = entry.refusalReason, entry.root.owner == .gradle {
                Button("Open Development Processes", action: onOpenProcesses)
                    .unswapControlButtonStyle()
                    .accessibilityIdentifier(UnswapAccessibilityID.cacheInspectorOpenProcesses)
            }
        }
        .animation(UnswapMotion.snappySpring(reduceMotion: reduceMotion), value: armedCacheID == entry.id)
        .motionStateAnimation(value: monitor.cacheMonitor.cleaningCacheID == entry.id)
    }

    @ViewBuilder
    func trashActionControls(for entry: CacheEntryStatus) -> some View {
        if armedCacheID == entry.id {
            Text(entry.trashConfirmation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .motionActionTransition()
            HStack(spacing: 8) {
                Button("Confirm Trash", role: .destructive) {
                    withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) { armedCacheID = nil }
                    Task { await monitor.cacheMonitor.cleanCache(rootID: entry.id) }
                }
                .unswapProminentButtonStyle()
                .disabled(monitor.cacheMonitor.isCleaningCaches)
                .accessibilityIdentifier(UnswapAccessibilityID.cacheInspectorConfirmTrash)
                .motionMatchedGeometry(id: "trashAction", in: actionNamespace, reduceMotion: reduceMotion)

                Button("Cancel") {
                    withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) { armedCacheID = nil }
                }
                .unswapControlButtonStyle()
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier(UnswapAccessibilityID.cacheInspectorCancelTrash)
                .motionActionTransition()
            }
        } else {
            Button("Move to Trash", role: .destructive) {
                withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) { armedCacheID = entry.id }
            }
            .unswapControlButtonStyle()
            .disabled(monitor.cacheMonitor.isCleaningCaches)
            .accessibilityIdentifier(UnswapAccessibilityID.cacheInspectorMoveToTrash)
            .motionMatchedGeometry(id: "trashAction", in: actionNamespace, reduceMotion: reduceMotion)
        }
    }

    func verdictDescription(for entry: CacheEntryStatus) -> LocalizedStringKey {
        if let reason = entry.refusalReason {
            return reason.displayMessage
        }
        switch entry.root.recoveryMode {
        case .automatic:
            return "Tools recreate this cache automatically when needed, and it moves to Trash."
        case .manualReinstall:
            return "Safe from code loss, but affected tools need a reinstall command before running."
        case .localArtifactsPossible:
            return "Remote packages restore automatically, but local-only artifacts may exist here."
        }
    }

    /// "Yes, delete now" read as a contradiction of the re-download notice under it for a cache used today.
    func headline(for entry: CacheEntryStatus, recency: CacheUsageRecency, hasNotice: Bool) -> LocalizedStringKey {
        guard entry.verdict == .safe, hasNotice, recency == .recent else {
            return entry.verdict.headline
        }
        return "Safe to delete, but used in the last 24 hours."
    }

    func recencyOrSizeNotice(for entry: CacheEntryStatus, recency: CacheUsageRecency) -> LocalizedStringKey? {
        // A sweep's newest file is the last failed retry, not a sign the files are in use.
        guard !entry.root.partialDownloadsOnly else { return nil }
        guard entry.canClean, entry.sizeBytes > 0 || entry.fileCount > 0 else { return nil }
        switch recency {
        case .recent:
            return "Deleting now means your next build will re-download it."
        case .stale:
            return "Not modified for over 2 weeks — a strong candidate for freeing disk space."
        case .normal:
            if entry.sizeBytes >= Self.largeCacheThresholdBytes {
                return "Over 1 GB — rebuilding or re-downloading it later will require network bandwidth."
            }
            return nil
        }
    }

    func lastModifiedText(for entry: CacheEntryStatus) -> Text {
        guard let date = entry.lastModifiedAt else { return Text("Unknown") }
        return Text(date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

private extension CacheSafetyCheck {
    var passedTitle: LocalizedStringKey {
        switch self {
        case .notSensitive: "Excludes source code and credential files"
        case .allowListed: "Allow-listed developer cache path"
        case .realFolder: "Verified real folder (not a symlink)"
        case .ownerAbsent: "Tool using this cache is not running"
        }
    }

    var notCheckedTitle: LocalizedStringKey {
        switch self {
        case .notSensitive: passedTitle  // the first check always runs
        case .allowListed: "Not checked: allow-listed path"
        case .realFolder: "Not checked: real folder"
        case .ownerAbsent: "Not checked: tool status"
        }
    }
}

struct BatchCacheConfirmBanner: View {
    let targets: [CacheEntryStatus]
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var totalBytes: UInt64 {
        targets.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    "Confirm safe cleanup (^[\(targets.count) cache](inflect: true))",
                    systemImage: "checkmark.shield"
                )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UnswapTone.safe.color)
                Spacer()
                Text(verbatim: cacheBytes(totalBytes))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(targets.prefix(8)) { target in
                    HStack(spacing: 6) {
                        Text(target.guide.title).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text(verbatim: cacheBytes(target.sizeBytes))
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    .font(.caption2)
                }
                if targets.count > 8 {
                    Text("And ^[\(targets.count - 8) more cache](inflect: true)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Text("Items move to macOS Trash so you can restore anytime. Caution caches are excluded.")
                .font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Move \(targets.count) to Trash", role: .destructive, action: onConfirm)
                    .unswapProminentButtonStyle()
                    .controlSize(.small)
                    .accessibilityIdentifier(UnswapAccessibilityID.cachesCleanSafeConfirm)
                Button("Cancel", action: onCancel)
                    .unswapControlButtonStyle()
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(UnswapAccessibilityID.cachesCleanSafeCancel)
                Spacer()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(UnswapTone.safe.calloutFill)
    }
}

import AppKit
import SwiftUI
import UnswapCore
import UnswapSystem

struct CacheInspectorPane: View {
    let monitor: UnswapMonitor
    let entry: CacheEntryStatus?
    @Binding var armedCacheID: String?
    let onOpenProcesses: () -> Void

    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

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
                    Divider()
                    actionsSection(for: entry)
                }
                .padding(16)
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
        let badge = Label(entry.verdict.badgeTitle, systemImage: entry.verdict.symbolName)
            .font(.caption.weight(.medium))
            .foregroundStyle(entry.verdict.tint)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(entry.verdict.tint.opacity(0.14), in: Capsule())

        let metrics = HStack(spacing: 6) {
            Text(verbatim: Self.sizeFormatter.string(fromByteCount: Int64(clamping: entry.sizeBytes)))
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
        return VStack(alignment: .leading, spacing: 6) {
            Label(verdict.headline, systemImage: verdict.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(verdict.tint)
            Text(verdictDescription(for: entry))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let notice = recencyOrSizeNotice(for: entry) {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(
                        entry.usageRecency() == .stale ? CacheVerdict.safe.tint : CacheVerdict.caution.tint
                    )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(verdict.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func impactSection(for entry: CacheEntryStatus) -> some View {
        let guide = entry.guide
        return VStack(alignment: .leading, spacing: 10) {
            impactItem(
                title: "What is inside",
                body: Text(guide.summary),
                symbol: "doc.text",
                tint: .secondary
            )
            impactItem(
                title: "Stays untouched",
                body: Text(guide.whatStaysSafe),
                symbol: "checkmark.circle",
                tint: CacheVerdict.safe.tint
            )
            impactItem(
                title: "After deleting",
                body: Text(guide.afterDeleting),
                symbol: entry.root.safetyLevel == .caution ? "exclamationmark.circle" : "arrow.clockwise",
                tint: entry.root.safetyLevel == .caution ? CacheVerdict.caution.tint : .secondary
            )
            impactItem(
                title: "Trash recovery",
                body: Text("Moved to macOS Trash instead of permanent deletion, so you can restore it anytime."),
                symbol: "trash",
                tint: .secondary
            )
        }
    }

    private func impactItem(
        title: LocalizedStringKey,
        body: Text,
        symbol: String,
        tint: Color
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 16)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                body
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func safetyChecksSection(for entry: CacheEntryStatus) -> some View {
        let allowListed = isAllowListed(for: entry)
        let nonSensitive = isNonSensitive(for: entry)
        let pathSafe = isPathSafe(for: entry)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Safety checks")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            safetyCheckRow(
                allowListed ? "Allow-listed developer cache path" : "Blocked: outside allow-listed caches",
                passed: allowListed
            )
            safetyCheckRow(
                nonSensitive
                    ? "Excludes source code and credential files"
                    : "Blocked: protected user or credential path",
                passed: nonSensitive
            )
            safetyCheckRow(
                pathCheckLabel(for: entry, passed: pathSafe),
                passed: pathSafe
            )
            if entry.root.requiresGradleAbsent {
                let gradleIdle = isGradleAbsent(for: entry)
                safetyCheckRow(
                    gradleIdle ? "No active Gradle daemon running" : "Active Gradle process detected",
                    passed: gradleIdle
                )
            }
        }
    }

    private func safetyCheckRow(_ title: LocalizedStringKey, passed: Bool) -> some View {
        Label(title, systemImage: passed ? "checkmark" : "xmark")
            .font(.caption)
            .foregroundStyle(passed ? Color.primary : CacheVerdict.caution.tint)
    }
}

private extension CacheInspectorPane {
    func metadataSection(for entry: CacheEntryStatus) -> some View {
        let formattedCount = Self.countFormatter.string(from: NSNumber(value: entry.fileCount))
            ?? "\(entry.fileCount)"
        return VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Category") {
                Text(entry.root.category.displayName)
            }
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
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.fullPath)])
            }
            if entry.canClean {
                if armedCacheID == entry.id {
                    Text("Move this cache to Trash? You can put it back from Trash anytime.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Button("Confirm Trash", role: .destructive) {
                            armedCacheID = nil
                            Task { await monitor.cleanCache(rootID: entry.id) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(monitor.cleaningCacheID != nil)

                        Button("Cancel") { armedCacheID = nil }
                    }
                } else {
                    Button("Move to Trash", role: .destructive) {
                        armedCacheID = entry.id
                    }
                    .disabled(monitor.cleaningCacheID != nil)
                }
            } else if case .ownerActive = entry.refusalReason {
                Button("Open Development Processes", action: onOpenProcesses)
            }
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

    func recencyOrSizeNotice(for entry: CacheEntryStatus) -> LocalizedStringKey? {
        guard entry.canClean, entry.sizeBytes > 0 || entry.fileCount > 0 else { return nil }
        switch entry.usageRecency() {
        case .recent:
            return "Used within the last 24 hours — deleting now will re-download on your next build."
        case .stale:
            return "Not modified for over 2 weeks — a strong candidate for freeing disk space."
        case .normal:
            if entry.sizeBytes >= Self.largeCacheThresholdBytes {
                return "Over 1 GB — rebuilding or re-downloading it later will require network bandwidth."
            }
            return nil
        }
    }

    func isAllowListed(for entry: CacheEntryStatus) -> Bool {
        switch entry.refusalReason {
        case .outsideHome, .notInAllowList, .excludedByUser: false
        default: true
        }
    }

    func isNonSensitive(for entry: CacheEntryStatus) -> Bool {
        switch entry.refusalReason {
        case .sensitivePathProtected, .containerUserFolderAlias: false
        default: true
        }
    }

    func isPathSafe(for entry: CacheEntryStatus) -> Bool {
        switch entry.refusalReason {
        case nil, .ownerActive, .ownerUnknown: true
        default: false
        }
    }

    func pathCheckLabel(for entry: CacheEntryStatus, passed: Bool) -> LocalizedStringKey {
        if passed { return "Verified real folder (not a symlink)" }
        if entry.refusalReason == .missing { return "Cache folder not found on disk" }
        return "Blocked by path safety check"
    }

    func isGradleAbsent(for entry: CacheEntryStatus) -> Bool {
        if case .ownerActive = entry.refusalReason { return false }
        if case .ownerUnknown = entry.refusalReason { return false }
        return true
    }

    func lastModifiedText(for entry: CacheEntryStatus) -> Text {
        guard let date = entry.lastModifiedAt else { return Text("Unknown") }
        return Text(date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

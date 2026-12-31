import Foundation
import SwiftUI
import UnswapCore
import UnswapSystem

enum CacheSortOrder: String, CaseIterable, Identifiable {
    case largest, safety, name

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .largest: "Largest"
        case .safety: "Safety"
        case .name: "Name"
        }
    }

    func sorted(_ entries: [CacheEntryStatus]) -> [CacheEntryStatus] {
        switch self {
        case .largest:
            entries.sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.id < $1.id }
        case .safety:
            entries.sorted { lhs, rhs in
                let leftRank = Self.safetyRank(lhs.verdict)
                let rightRank = Self.safetyRank(rhs.verdict)
                if leftRank != rightRank { return leftRank < rightRank }
                return lhs.sizeBytes != rhs.sizeBytes ? lhs.sizeBytes > rhs.sizeBytes : lhs.id < rhs.id
            }
        case .name:
            entries
                .map { ($0, String(localized: $0.guide.title)) }
                .sorted { lhs, rhs in
                    let order = lhs.1.localizedStandardCompare(rhs.1)
                    if order != .orderedSame { return order == .orderedAscending }
                    if lhs.0.sizeBytes != rhs.0.sizeBytes { return lhs.0.sizeBytes > rhs.0.sizeBytes }
                    return lhs.0.id < rhs.0.id
                }
                .map(\.0)
        }
    }

    private static func safetyRank(_ verdict: CacheVerdict) -> Int {
        switch verdict {
        case .safe: 0
        case .caution: 1
        case .blocked: 2
        }
    }
}

struct BatchCacheSummary: Equatable {
    let movedCount: Int
    let movedBytes: UInt64
    let trashedAny: Bool
    let refusedCount: Int
    let failedCount: Int

    var tone: UnswapTone {
        if failedCount > 0 { return .critical }
        if refusedCount > 0 || movedCount == 0 { return .caution }
        return .safe
    }

    @MainActor
    var summaryText: LocalizedStringKey {
        let sizeText = cacheBytes(movedBytes)
        if movedCount == 0 {
            if failedCount > 0 { return "Failed to move selected caches to Trash." }
            return "Selected caches were no longer eligible to clean."
        }
        let issues = refusedCount + failedCount
        if trashedAny {
            if issues > 0 {
                return """
                Moved ^[\(movedCount) cache](inflect: true) (\(sizeText)) to Trash; \(issues) skipped or failed.
                """
            }
            return """
            Moved ^[\(movedCount) cache](inflect: true) (\(sizeText)) to Trash. Empty the Trash to free the space.
            """
        }
        if issues > 0 {
            return "Removed ^[\(movedCount) cache](inflect: true) (\(sizeText)); \(issues) skipped or failed."
        }
        return "Removed ^[\(movedCount) cache](inflect: true) (\(sizeText))."
    }
}

extension CacheCleanupOutcome {
    var tone: UnswapTone {
        switch self {
        case .cleaned: .safe
        case .refused, .wouldClean: .caution
        case .failed: .critical
        }
    }

    @MainActor
    func displayMessage(cleanedBytes: UInt64?) -> LocalizedStringKey {
        switch self {
        case .cleaned(let root, let trashed):
            let title = String(localized: root.guide.title)
            if let bytes = cleanedBytes {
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

extension UnswapTone {
    var outcomeSymbolName: String {
        switch self {
        case .safe: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "xmark.circle.fill"
        default: "info.circle"
        }
    }
}

/// Developer cache list, refresh and cleanup state. Split out of UnswapMonitor: caches are scanned on demand,
/// not on the process polling loop.
@Observable
final class CacheMonitor {
    private(set) var caches: [CacheEntryStatus]?
    private(set) var isRefreshingCaches = false
    private(set) var cleaningCacheID: String?
    private(set) var cleaningBatchCaches = false
    private(set) var pendingRemovedCacheIDs: Set<String> = []
    private(set) var lastCacheOutcome: CacheCleanupOutcome?
    private(set) var lastCleanedSizeBytes: UInt64?
    private(set) var lastBatchCacheSummary: BatchCacheSummary?
    /// Size change per root over recent scans; empty until there is a day of history.
    private(set) var growth: [String: CacheGrowth] = [:]
    @ObservationIgnored var onDiskChanged: (() -> Void)?
    private let cacheScanner: CacheScanner
    private let sizeHistory = CacheSizeHistoryStore()
    @ObservationIgnored nonisolated(unsafe) private var cacheTask: Task<Void, Never>?
    @ObservationIgnored private var lastCacheScanAt: ContinuousClock.Instant?

    var isCleaningCaches: Bool { cleaningCacheID != nil || cleaningBatchCaches }

    init(scanner: CacheScanner = CacheScanner()) {
        cacheScanner = scanner
    }

    deinit {
        cacheTask?.cancel()
    }

    func refreshCaches(ifOlderThan maxAge: Duration? = nil) {
        guard !isCleaningCaches else { return }
        // A scan already running is fresh enough for "if older than" callers; restarting it would only delay it.
        if let maxAge, isRefreshingCaches || caches != nil && lastCacheScanAt.map({
            $0.duration(to: ContinuousClock().now) < maxAge
        }) == true {
            return
        }
        cacheTask?.cancel()
        isRefreshingCaches = true
        let scanner = cacheScanner
        let sizeHistory = sizeHistory
        cacheTask = Task { [weak self] in
            // Detached tasks do not inherit cancellation; forward it so a new refresh stops the old walk.
            let scan = Task.detached(priority: .utility) { await scanner.scan() }
            let entries = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
            guard !Task.isCancelled else { return }
            let sizes = Dictionary(entries.map { ($0.id, $0.sizeBytes) }, uniquingKeysWith: { first, _ in first })
            let trends = await sizeHistory.record(sizes)
            // A newer refresh may have started during the history write; its results win.
            guard !Task.isCancelled else { return }
            self?.growth = trends
            self?.caches = entries
            self?.pendingRemovedCacheIDs.removeAll()
            self?.lastCacheScanAt = ContinuousClock().now
            self?.isRefreshingCaches = false
        }
    }

    private func cancelInFlightScan() async {
        let task = cacheTask
        cacheTask = nil
        isRefreshingCaches = false
        task?.cancel()
        await task?.value
    }

    func cleanCache(rootID: String) async {
        guard !isCleaningCaches else { return }
        let removedBytes = caches?.first(where: { $0.id == rootID })?.sizeBytes
        cleaningCacheID = rootID
        lastBatchCacheSummary = nil
        await cancelInFlightScan()
        let scanner = cacheScanner
        let outcome = await Task.detached(priority: .userInitiated) {
            await scanner.clean(rootID: rootID)
        }.value
        if case .cleaned = outcome {
            await sizeHistory.forget([rootID])
            lastCleanedSizeBytes = removedBytes
            pendingRemovedCacheIDs.insert(rootID)
            onDiskChanged?()
        } else {
            lastCleanedSizeBytes = nil
        }
        lastCacheOutcome = outcome
        cleaningCacheID = nil
        refreshCaches()
    }

    private struct CleanResult: Sendable {
        let rootID: String
        let sizeBytes: UInt64
        let outcome: CacheCleanupOutcome
    }

    /// Routes every requested ID individually through `scanner.clean(rootID:)` for live revalidation and
    /// Trash-first recovery, strictly skipping non-safe or ineligible entries.
    func cleanSafeCaches(ids: Set<String>) async {
        guard !isCleaningCaches, !ids.isEmpty else { return }
        let targets = (caches ?? [])
            .filter { ids.contains($0.id) && $0.canClean && $0.root.safetyLevel == .safe && $0.root.selectedByDefault }
            .map { ($0.id, $0.sizeBytes) }
        let preRefused = max(0, ids.count - targets.count)

        cleaningBatchCaches = true
        lastCacheOutcome = nil
        lastCleanedSizeBytes = nil
        lastBatchCacheSummary = nil
        await cancelInFlightScan()

        let scanner = cacheScanner
        let results = await Task.detached(priority: .userInitiated) {
            var batch: [CleanResult] = []
            for (rootID, sizeBytes) in targets {
                let outcome = await scanner.clean(rootID: rootID)
                batch.append(CleanResult(rootID: rootID, sizeBytes: sizeBytes, outcome: outcome))
            }
            return batch
        }.value

        let (removedIDs, summary) = Self.summarizeBatch(results, preRefused: preRefused)
        pendingRemovedCacheIDs.formUnion(removedIDs)
        await sizeHistory.forget(removedIDs)
        lastBatchCacheSummary = summary
        cleaningBatchCaches = false
        refreshCaches()
        if summary.movedCount > 0 { onDiskChanged?() }
    }

    private static func summarizeBatch(_ results: [CleanResult], preRefused: Int) -> (Set<String>, BatchCacheSummary) {
        var refusedCount = preRefused
        var movedCount = 0
        var movedBytes: UInt64 = 0
        var trashedAny = false
        var failedCount = 0
        var removedIDs: Set<String> = []
        for item in results {
            switch item.outcome {
            case .cleaned(_, let trashed):
                movedCount += 1
                movedBytes &+= item.sizeBytes
                trashedAny = trashedAny || trashed
                removedIDs.insert(item.rootID)
            case .refused, .wouldClean:
                refusedCount += 1
            case .failed:
                failedCount += 1
            }
        }
        let summary = BatchCacheSummary(
            movedCount: movedCount, movedBytes: movedBytes, trashedAny: trashedAny,
            refusedCount: refusedCount, failedCount: failedCount
        )
        return (removedIDs, summary)
    }

    func dismissCacheOutcome() {
        lastCacheOutcome = nil
        lastCleanedSizeBytes = nil
        lastBatchCacheSummary = nil
    }
}

struct CacheEntryRow: View {
    let entry: CacheEntryStatus
    var isCleaning = false
    var growth: CacheGrowth?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: entry.guide.symbolName)
                .rowTint(entry.verdict.tint)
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
                    .foregroundStyle(.secondary)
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
            if growth?.isFast == true {
                StatusPill("Growing fast", tone: .caution, compact: true)
            }
            Text(secondaryNote)
                .font(.caption)
                .rowTint(entry.verdict == .blocked ? UnswapTone.critical.color : .secondary)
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

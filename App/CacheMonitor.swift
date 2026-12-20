import Foundation
import UnswapCore
import UnswapSystem

/// Developer cache list, refresh and cleanup state. Split out of UnswapMonitor: caches are scanned on demand,
/// not on the process polling loop.
@Observable
final class CacheMonitor {
    private(set) var caches: [CacheEntryStatus]?
    private(set) var isRefreshingCaches = false
    private(set) var cleaningCacheID: String?
    private(set) var lastCacheOutcome: CacheCleanupOutcome?
    private let cacheScanner: CacheScanner
    @ObservationIgnored private var cacheTask: Task<Void, Never>?
    @ObservationIgnored private var lastCacheScanAt: ContinuousClock.Instant?

    init(scanner: CacheScanner = CacheScanner()) {
        cacheScanner = scanner
    }

    func refreshCaches(ifOlderThan maxAge: Duration? = nil) {
        // A scan already running is fresh enough for "if older than" callers; restarting it would only delay it.
        if let maxAge, isRefreshingCaches || caches != nil && lastCacheScanAt.map({
            $0.duration(to: ContinuousClock().now) < maxAge
        }) == true {
            return
        }
        cacheTask?.cancel()
        isRefreshingCaches = true
        let scanner = cacheScanner
        cacheTask = Task { [weak self] in
            // Detached tasks do not inherit cancellation; forward it so a new refresh stops the old walk.
            let scan = Task.detached(priority: .utility) { await scanner.scan() }
            let entries = await withTaskCancellationHandler { await scan.value } onCancel: { scan.cancel() }
            guard !Task.isCancelled else { return }
            self?.caches = entries
            self?.lastCacheScanAt = ContinuousClock().now
            self?.isRefreshingCaches = false
        }
    }

    func cleanCache(rootID: String) async {
        guard cleaningCacheID == nil else { return }
        cleaningCacheID = rootID
        let scanner = cacheScanner
        let outcome = await Task.detached(priority: .userInitiated) {
            await scanner.clean(rootID: rootID)
        }.value
        lastCacheOutcome = outcome
        cleaningCacheID = nil
        refreshCaches()
    }

    func dismissCacheOutcome() { lastCacheOutcome = nil }
}

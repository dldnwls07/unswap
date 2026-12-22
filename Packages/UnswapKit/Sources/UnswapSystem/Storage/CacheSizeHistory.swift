import Foundation
import UnswapCore

/// Cache root sizes over time in `~/Library/Application Support/Unswap/cache-sizes.json`.
/// Holds catalog root IDs and byte counts only, never paths. Losing it only resets the trends.
public actor CacheSizeHistoryStore {
    /// 40 roots × 60 samples is about 150 KB; anything far larger is not ours.
    static let maxReadBytes = 1 << 20

    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.fileURL = base
                .appendingPathComponent("Unswap", isDirectory: true)
                .appendingPathComponent("cache-sizes.json")
        }
    }

    /// Records one scan's sizes by root ID and returns each root's trend (absent without a day of history).
    public func record(_ sizes: [String: UInt64], at now: Date = Date()) -> [String: CacheGrowth] {
        var history = load()
        var trends: [String: CacheGrowth] = [:]
        for (id, bytes) in sizes {
            let samples = history[id] ?? []
            trends[id] = CacheGrowth.trend(currentBytes: bytes, at: now, samples: samples)
            history[id] = CacheGrowth.record(bytes, at: now, into: samples)
        }
        // Roots missing from this scan keep their history until it expires.
        history = history
            .mapValues { $0.filter { now.timeIntervalSince($0.date) <= CacheGrowth.retention } }
            .filter { !$0.value.isEmpty }
        save(history)
        return trends
    }

    /// Starts these roots' history over after a cleanup, so regrowth is measured from the clean state
    /// instead of being hidden behind the larger size before it.
    public func forget(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        var history = load()
        guard history.keys.contains(where: ids.contains) else { return }
        for id in ids { history[id] = nil }
        save(history)
    }

    private func load() -> [String: [CacheSizeSample]] {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return [:] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maxReadBytes + 1), data.count <= Self.maxReadBytes else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: [CacheSizeSample]].self, from: data)) ?? [:]
    }

    private func save(_ history: [String: [CacheSizeSample]]) {
        let dirURL = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: dirURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

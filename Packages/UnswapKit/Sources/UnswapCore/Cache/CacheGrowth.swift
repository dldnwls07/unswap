import Foundation

/// One cache root's measured size at one scan.
public struct CacheSizeSample: Codable, Hashable, Sendable {
    public let date: Date
    public let bytes: UInt64

    public init(date: Date, bytes: UInt64) {
        self.date = date
        self.bytes = bytes
    }
}

/// How a cache root's size changed over recent scans. Pure: the App stores samples and shows the trend.
public struct CacheGrowth: Hashable, Sendable {
    /// Keep at most one sample per root this often; scans in between do not add one.
    public static let sampleSpacing: TimeInterval = 12 * 60 * 60
    public static let retention: TimeInterval = 30 * 24 * 60 * 60
    public static let window: TimeInterval = 7 * 24 * 60 * 60
    /// A trend needs history at least this long; a few hours of noise is not a trend.
    public static let minimumSpan: TimeInterval = 24 * 60 * 60
    /// Growing this much per day on average reads as runaway (the 141 GB `.tmp` case grew far faster).
    /// Above 1 GiB so a first large Xcode build alone does not raise it.
    public static let fastBytesPerDay: Double = Double(2 << 30)

    /// Current size minus the oldest sample inside the window. Negative after a cleanup.
    public let deltaBytes: Int64
    public let span: TimeInterval

    public var days: Int { max(1, Int((span / (24 * 60 * 60)).rounded())) }

    /// Average change per day over `span`.
    public var bytesPerDay: Double { Double(deltaBytes) / (span / (24 * 60 * 60)) }

    public var isFast: Bool { bytesPerDay >= Self.fastBytesPerDay }

    /// The samples to keep after a scan measured `bytes` at `now`: drops ones past retention or from the
    /// future (clock changes), and adds this one unless the newest kept sample is less than `sampleSpacing` old.
    public static func record(_ bytes: UInt64, at now: Date, into samples: [CacheSizeSample]) -> [CacheSizeSample] {
        var kept = samples.filter { $0.date <= now && now.timeIntervalSince($0.date) <= retention }
        if kept.last.map({ now.timeIntervalSince($0.date) >= sampleSpacing }) ?? true {
            kept.append(CacheSizeSample(date: now, bytes: bytes))
        }
        return kept
    }

    /// The trend from the oldest sample in the last `window` to the current size, or nil without a day of history.
    public static func trend(currentBytes: UInt64, at now: Date, samples: [CacheSizeSample]) -> CacheGrowth? {
        guard let oldest = samples.first(where: { $0.date <= now && now.timeIntervalSince($0.date) <= window }) else {
            return nil
        }
        let span = now.timeIntervalSince(oldest.date)
        guard span >= minimumSpan else { return nil }
        let delta = Int64(clamping: currentBytes) &- Int64(clamping: oldest.bytes)
        return CacheGrowth(deltaBytes: delta, span: span)
    }
}

import Foundation
import Testing
@testable import UnswapCore

struct CacheGrowthTests {
    private let gib: UInt64 = 1 << 30
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func hours(_ value: Double) -> Date { start.addingTimeInterval(value * 3600) }

    @Test func recordKeepsOneSamplePerSpacingAndDropsExpiredOrFutureSamples() {
        var samples = CacheGrowth.record(gib, at: hours(0), into: [])
        samples = CacheGrowth.record(2 * gib, at: hours(3), into: samples)
        #expect(samples.map(\.bytes) == [gib])
        samples = CacheGrowth.record(2 * gib, at: hours(12), into: samples)
        #expect(samples.map(\.bytes) == [gib, 2 * gib])

        // 31 days later the first two are past retention.
        samples = CacheGrowth.record(3 * gib, at: hours(31 * 24), into: samples)
        #expect(samples.map(\.bytes) == [3 * gib])

        // A clock set back drops samples dated after "now" instead of blocking new ones.
        samples = CacheGrowth.record(gib, at: hours(10), into: samples)
        #expect(samples.map(\.bytes) == [gib])
    }

    @Test func noTrendWithoutADayOfHistory() {
        let samples = [CacheSizeSample(date: hours(0), bytes: gib)]
        #expect(CacheGrowth.trend(currentBytes: 9 * gib, at: hours(20), samples: samples) == nil)
        #expect(CacheGrowth.trend(currentBytes: 9 * gib, at: hours(0), samples: []) == nil)
    }

    @Test func trendComparesCurrentSizeWithOldestSampleInTheWindow() throws {
        let samples = [
            CacheSizeSample(date: hours(0), bytes: 50 * gib),  // outside the 7-day window at hour 200
            CacheSizeSample(date: hours(48), bytes: 2 * gib),
            CacheSizeSample(date: hours(120), bytes: 4 * gib)
        ]
        let trend = try #require(CacheGrowth.trend(currentBytes: 5 * gib, at: hours(200), samples: samples))
        #expect(trend.deltaBytes == Int64(3 * gib))
        #expect(trend.days == 6)
        #expect(!trend.isFast)
    }

    @Test func runawayGrowthIsFastAndCleanupShowsAsShrinking() throws {
        let samples = [CacheSizeSample(date: hours(0), bytes: gib)]
        let runaway = try #require(CacheGrowth.trend(currentBytes: 40 * gib, at: hours(48), samples: samples))
        #expect(runaway.isFast)

        let cleaned = try #require(CacheGrowth.trend(currentBytes: 0, at: hours(48), samples: samples))
        #expect(cleaned.deltaBytes == -Int64(gib))
        #expect(!cleaned.isFast)
    }
}

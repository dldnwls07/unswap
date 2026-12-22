import Foundation
import Testing
import UnswapCore
@testable import UnswapSystem

struct CacheSizeHistoryTests {
    private let gib: UInt64 = 1 << 30
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("unswap-cache-sizes-\(UUID())", isDirectory: true)
            .appendingPathComponent("cache-sizes.json")
    }

    @Test func trendAppearsAfterADayAndPersistsAcrossStores() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let first = await CacheSizeHistoryStore(fileURL: url).record(["npm": gib, "gradle": 2 * gib], at: start)
        #expect(first.isEmpty)

        // A new store (app relaunch) reads the same file.
        let later = await CacheSizeHistoryStore(fileURL: url)
            .record(["npm": 9 * gib, "gradle": 2 * gib], at: start.addingTimeInterval(2 * 86400))
        let npm = try #require(later["npm"])
        #expect(npm.deltaBytes == Int64(8 * gib))
        #expect(npm.isFast)
        #expect(later["gradle"]?.deltaBytes == 0)

        let saved = try String(contentsOf: url, encoding: .utf8)
        #expect(!saved.contains("/"))  // root IDs and sizes only, no paths
    }

    @Test func forgetRestartsHistoryAfterACleanup() async {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = CacheSizeHistoryStore(fileURL: url)
        _ = await store.record(["npm": 20 * gib, "gradle": gib], at: start)
        await store.forget(["npm"])
        // Regrowth after the cleanup is measured from the clean state, not hidden behind the old 20 GiB.
        _ = await store.record(["npm": 0, "gradle": gib], at: start.addingTimeInterval(3600))
        let next = await store.record(["npm": 5 * gib, "gradle": gib], at: start.addingTimeInterval(26 * 3600))
        #expect(next["npm"]?.deltaBytes == Int64(5 * gib))
        #expect(next["npm"]?.isFast == true)
        #expect(next["gradle"]?.deltaBytes == 0)
    }

    @Test func unreadableOrOversizedFileStartsOver() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

        try Data("not json".utf8).write(to: url)
        #expect(await CacheSizeHistoryStore(fileURL: url).record(["npm": gib], at: start).isEmpty)

        try Data(count: CacheSizeHistoryStore.maxReadBytes + 1).write(to: url)
        #expect(await CacheSizeHistoryStore(fileURL: url).record(["npm": gib], at: start).isEmpty)
        // The oversized file was replaced by a valid one.
        let next = await CacheSizeHistoryStore(fileURL: url).record(["npm": gib], at: start.addingTimeInterval(86400))
        #expect(next["npm"]?.deltaBytes == 0)
    }
}

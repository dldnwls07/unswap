import Foundation
import Testing
@testable import unswap_cli

@Suite struct WatchOutputTests {
    private let seoul = TimeZone(secondsFromGMT: 9 * 3600)!

    private func event(previousState: String?, version: String?) -> WatchEvent {
        WatchEvent(
            epochSeconds: 1_797_695_504, event: previousState == nil ? "appeared" : "changed", pid: 32746,
            startMicros: 1, tool: "gradle", version: version, state: "idle",
            previousState: previousState, memoryBytes: 1
        )
    }

    @Test func textLineShowsLocalISOTimeInsteadOfEpochSeconds() {
        #expect(watchTextLine(event(previousState: nil, version: "9.9.0"), timeZone: seoul)
            == "[2026-12-20T00:51:44+09:00] appeared PID 32746 (gradle 9.9.0): idle")
        #expect(watchTextLine(event(previousState: "observing", version: nil), timeZone: seoul)
            == "[2026-12-20T00:51:44+09:00] changed PID 32746 (gradle): observing -> idle")
    }

    @Test func ndjsonEncodingIncludesSchemaTimestampEpochAndUnescapedSlashes() throws {
        let sample = WatchEvent(
            epochSeconds: 1_797_695_504,
            event: "changed",
            pid: 32746,
            startMicros: 99,
            tool: "node/vite",
            version: "1.0/beta",
            state: "idle",
            previousState: "observing",
            memoryBytes: 4096
        )
        let line = try encodeWatchEvent(sample)
        #expect(!line.contains("\n"))
        #expect(!line.contains("\\/"))
        #expect(line.contains("\"tool\":\"node/vite\""))
        #expect(line.contains("\"version\":\"1.0/beta\""))

        let object = try #require(
            JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        )
        #expect(object["schema"] as? Int == 1)
        #expect(object["timestamp"] as? String == "2026-12-19T15:51:44Z")
        #expect(object["epochSeconds"] as? Int64 == 1_797_695_504)
        #expect(object["event"] as? String == "changed")
        #expect(object["pid"] as? Int == 32746)
        #expect(object["startMicros"] as? Int == 99)
        #expect(object["state"] as? String == "idle")
        #expect(object["previousState"] as? String == "observing")
        #expect(object["memoryBytes"] as? Int == 4096)
    }

    @Test func ndjsonEncodingOmitsNilOptionalFieldsAndPreservesSchemaDefault() throws {
        let line = try encodeWatchEvent(event(previousState: nil, version: nil))
        let object = try #require(
            JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        )
        #expect(object["schema"] as? Int == 1)
        #expect(object["timestamp"] as? String == "2026-12-19T15:51:44Z")
        #expect(object["epochSeconds"] as? Int64 == 1_797_695_504)
        #expect(object["previousState"] == nil)
        #expect(object["version"] == nil)
    }

    @Test func delayTrackerDeduplicatesWarningAndEmitsRecoveryOnce() {
        var tracker = ScanDelayTracker()
        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordSuccess() == nil)

        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordFailure() == "Warning: scan delayed (3 consecutive failures).")
        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordSuccess() == "Scan recovered.")
        #expect(tracker.recordSuccess() == nil)

        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordFailure() == nil)
        #expect(tracker.recordFailure() == "Warning: scan delayed (3 consecutive failures).")
    }
}

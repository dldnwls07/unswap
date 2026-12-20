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
}

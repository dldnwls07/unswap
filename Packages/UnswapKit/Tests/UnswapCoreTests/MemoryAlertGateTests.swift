import Testing
@testable import UnswapCore

struct MemoryAlertGateTests {
    private static let gib: UInt64 = 1 << 30
    private let total = 24 * gib  // swap threshold 6 GiB, re-arms below 3 GiB

    private func stats(_ pressure: MemoryStats.Pressure = .normal, swapGiB: UInt64 = 0) -> MemoryStats {
        MemoryStats(totalBytes: total, usedBytes: total / 2, swapUsedBytes: swapGiB * Self.gib, pressure: pressure)
    }

    private func minutes(_ value: Int64) -> Duration { .seconds(value * 60) }

    @Test func swapThresholdIsAQuarterOfRAMWithA2GiBFloor() {
        #expect(MemoryAlertGate.swapThreshold(totalBytes: 24 * Self.gib) == 6 * Self.gib)
        #expect(MemoryAlertGate.swapThreshold(totalBytes: 4 * Self.gib) == 2 * Self.gib)
    }

    @Test func normalMemoryNeverAlerts() {
        var gate = MemoryAlertGate()
        for minute in 0..<200 {
            #expect(gate.evaluate(stats(swapGiB: 5), now: minutes(Int64(minute))) == nil)
        }
    }

    @Test func pressureAlertsOnceUntilItClears() {
        var gate = MemoryAlertGate()
        #expect(gate.evaluate(stats(.warning), now: minutes(0)) == .pressure)
        // Still high, and escalating, long past the cooldown: the same episode is not repeated.
        #expect(gate.evaluate(stats(.critical), now: minutes(1)) == nil)
        #expect(gate.evaluate(stats(.warning), now: minutes(120)) == nil)
        // It clears, then returns after the cooldown: a new episode alerts.
        #expect(gate.evaluate(stats(.normal), now: minutes(121)) == nil)
        #expect(gate.evaluate(stats(.warning), now: minutes(122)) == .pressure)
    }

    @Test func cooldownSwallowsAnEpisodeThatStartsInsideIt() {
        var gate = MemoryAlertGate()
        #expect(gate.evaluate(stats(.warning), now: minutes(0)) == .pressure)
        #expect(gate.evaluate(stats(.normal), now: minutes(5)) == nil)
        #expect(gate.evaluate(stats(.warning), now: minutes(10)) == nil)
        // The swallowed episode does not fire late once the cooldown ends.
        #expect(gate.evaluate(stats(.warning), now: minutes(61)) == nil)
    }

    @Test func swapAlertsWhenCrossingTheThresholdAndRearmsBelowHalf() {
        var gate = MemoryAlertGate()
        #expect(gate.evaluate(stats(swapGiB: 5), now: minutes(0)) == nil)
        #expect(gate.evaluate(stats(swapGiB: 6), now: minutes(1)) == .swap)
        // Dipping just under the threshold and back does not re-alert (hysteresis).
        #expect(gate.evaluate(stats(swapGiB: 4), now: minutes(70)) == nil)
        #expect(gate.evaluate(stats(swapGiB: 7), now: minutes(71)) == nil)
        #expect(gate.evaluate(stats(swapGiB: 2), now: minutes(72)) == nil)
        #expect(gate.evaluate(stats(swapGiB: 6), now: minutes(73)) == .swap)
    }

    @Test func pressureAndSwapTogetherSendOneAlert() {
        var gate = MemoryAlertGate()
        #expect(gate.evaluate(stats(.critical, swapGiB: 8), now: minutes(0)) == .pressure)
        #expect(gate.evaluate(stats(.critical, swapGiB: 8), now: minutes(90)) == nil)
    }
}

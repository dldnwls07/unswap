import Foundation

/// Decides when a calm low-memory notification is due. It only judges: the App posts the
/// notification, and a notification never cleans anything.
///
/// Each condition alerts once when it starts, then stays quiet until it clears (pressure back to
/// normal, swap below half its threshold). All alerts share one cooldown, so a machine that keeps
/// flapping is told at most once per `cooldown`.
public struct MemoryAlertGate: Sendable {
    public enum Reason: String, Sendable, Equatable { case pressure, swap }

    public static let cooldown: Duration = .seconds(60 * 60)

    private var pressureArmed = true
    private var swapArmed = true
    private var lastAlert: Duration?

    public init() {}

    /// Swap that counts as building up: a quarter of RAM, at least 2 GiB.
    public static func swapThreshold(totalBytes: UInt64) -> UInt64 {
        max(2 << 30, totalBytes / 4)
    }

    /// `now` is monotonic time since any fixed start. Returns the reason to notify, or nil.
    public mutating func evaluate(_ stats: MemoryStats, now: Duration) -> Reason? {
        let threshold = Self.swapThreshold(totalBytes: stats.totalBytes)
        let pressureHigh = stats.pressure != .normal
        let swapHigh = stats.swapUsedBytes >= threshold
        if !pressureHigh { pressureArmed = true }
        if stats.swapUsedBytes < threshold / 2 { swapArmed = true }

        let reason: Reason
        if pressureHigh && pressureArmed {
            reason = .pressure
        } else if swapHigh && swapArmed {
            reason = .swap
        } else {
            return nil
        }
        // A condition that starts during the cooldown is used up, not saved for later: it would arrive late.
        if pressureHigh { pressureArmed = false }
        if swapHigh { swapArmed = false }
        if let lastAlert, now - lastAlert < Self.cooldown { return nil }
        lastAlert = now
        return reason
    }
}

// Time and settings ports. Core never reads a real clock (Notion 02 · 구조 불변식 4).

/// One reading of all three clocks, taken together.
public struct TimeReading: Hashable, Sendable {
    /// Wall time since the Unix epoch. Display only; never used for durations.
    public let wall: Duration
    /// Monotonic, includes sleep (CLOCK_MONOTONIC_RAW / ContinuousClock).
    public let continuous: Duration
    /// Monotonic, excludes sleep (CLOCK_UPTIME_RAW / SuspendingClock).
    public let suspending: Duration

    public init(wall: Duration, continuous: Duration, suspending: Duration) {
        self.wall = wall
        self.continuous = continuous
        self.suspending = suspending
    }
}

public protocol TimeSource: Sendable {
    func now() -> TimeReading
}

public struct CoreSettings: Hashable, Sendable {
    /// Clamped to `IdlePolicy.idleThresholdRange`.
    public let idleThreshold: Duration
    public let protectedIdentities: Set<ProcessIdentity>
    public let protectedTools: Set<ToolID>
    public let disabledRules: Set<ToolID>

    public init(
        idleThreshold: Duration = .seconds(60 * 60),
        protectedIdentities: Set<ProcessIdentity> = [],
        protectedTools: Set<ToolID> = [],
        disabledRules: Set<ToolID> = []
    ) {
        let range = IdlePolicy.idleThresholdRange
        self.idleThreshold = min(max(idleThreshold, range.lowerBound), range.upperBound)
        self.protectedIdentities = protectedIdentities
        self.protectedTools = protectedTools
        self.disabledRules = disabledRules
    }
}

public protocol SettingsSource: Sendable {
    func current() -> CoreSettings
}

extension CoreSettings: SettingsSource {
    public func current() -> CoreSettings { self }
}

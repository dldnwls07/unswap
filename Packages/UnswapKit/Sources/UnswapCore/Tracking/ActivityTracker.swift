// Per-identity activity history. Pure: time arrives as TimeReading values.

/// Provisional thresholds (Notion 02 · 판정 기준).
public struct IdlePolicy: Hashable, Sendable {
    public static let idleThresholdRange: ClosedRange<Duration> = .seconds(15 * 60) ... .seconds(3 * 60 * 60)
    /// `idleThresholdRange` in whole minutes, for settings UI and storage.
    public static let idleMinutesRange: ClosedRange<Int> =
        Int(idleThresholdRange.lowerBound / .seconds(60)) ... Int(idleThresholdRange.upperBound / .seconds(60))

    public static func clampedIdleMinutes(_ minutes: Int) -> Int {
        min(max(minutes, idleMinutesRange.lowerBound), idleMinutesRange.upperBound)
    }

    /// Average CPU over the sample interval, percent of one core.
    public var cpuPercent: Double = 2
    public var diskBytesPerMinute: Double = 2 * 1024 * 1024
    public var quietWindow: Duration = .seconds(90)
    public var quietSamples = 3
    /// Intervals longer than this never count as quiet (activity in them still counts).
    public var maxGap: Duration = .seconds(120)
    /// Shortest window revalidation measures rates over. Gate 0 measured idle CPU at 3s samples;
    /// a few milliseconds of JVM housekeeping would read as activity over a shorter window.
    public var minRateWindow: Duration = .seconds(3)
    /// continuous − suspending growing by at least this between samples means the Mac slept.
    public var sleepDetection: Duration = .seconds(5)
    /// No SafeCandidate this long after wake.
    public var wakeHold: Duration = .seconds(5 * 60)

    public init() {}
}

public enum Activity: Hashable, Sendable {
    /// Activity evidence in this scan.
    case active
    /// Quiet now, quiet window not yet satisfied.
    case observing
    case quiet(idleFor: Duration, wakeHold: Bool)
}

public struct ActivityTracker: Sendable {
    struct Entry: Sendable {
        /// Latest of first observation, last activity and last wake. Sleep never counts as idle.
        var idleSince: Duration
        var lastReading: TimeReading
        var cpuTime: Duration
        var diskIOBytes: UInt64
        var quiet: Duration = .zero
        var quietSamples = 0
    }

    public let policy: IdlePolicy
    private var entries: [ProcessIdentity: Entry] = [:]
    private var now: TimeReading?
    private var wokeAt: Duration?

    public init(policy: IdlePolicy = IdlePolicy()) {
        self.policy = policy
    }

    /// Call once per scan, before `rateEvidence`/`record`.
    public mutating func advance(to reading: TimeReading) {
        if let last = now,
           (reading.continuous - last.continuous) - (reading.suspending - last.suspending) >= policy.sleepDetection {
            wokeAt = reading.continuous
        }
        now = reading
    }

    /// CPU and disk rates since this identity's previous sample, over awake time only.
    public func rateEvidence(for process: ProcessSnapshot) -> [Evidence] {
        guard let now, let entry = entries[process.id] else { return [] }
        let awake = now.suspending - entry.lastReading.suspending
        guard awake > .zero else { return [] }
        let cpu = process.cpuTime > entry.cpuTime ? (process.cpuTime - entry.cpuTime) / awake * 100 : 0
        let ioBytes = process.diskIOBytes > entry.diskIOBytes ? Double(process.diskIOBytes - entry.diskIOBytes) : 0
        let disk = ioBytes / (awake / .seconds(60))
        return [
            Evidence(.cpuRate, pointsToIdle: cpu < policy.cpuPercent, value: cpu),
            Evidence(.diskIORate, pointsToIdle: disk < policy.diskBytesPerMinute, value: disk)
        ]
    }

    public mutating func record(_ process: ProcessSnapshot, evidence: [Evidence]) -> Activity {
        guard let now else { preconditionFailure("advance(to:) before record") }
        let isActive = evidence.contains { !$0.pointsToIdle }
        var entry = entries[process.id] ?? Entry(
            idleSince: now.continuous, lastReading: now,
            cpuTime: process.cpuTime, diskIOBytes: process.diskIOBytes)
        let sleptSinceLastSample = (now.continuous - entry.lastReading.continuous)
            - (now.suspending - entry.lastReading.suspending) >= policy.sleepDetection

        if isActive || sleptSinceLastSample {
            // Like resuming from pause: idle restarts from now and needs a fresh quiet window.
            entry.idleSince = now.continuous
            entry.quiet = .zero
            entry.quietSamples = 0
        } else if now.continuous > entry.lastReading.continuous,
                  now.continuous - entry.lastReading.continuous <= policy.maxGap {
            entry.quiet += now.suspending - entry.lastReading.suspending
            entry.quietSamples += 1
        }
        entry.lastReading = now
        entry.cpuTime = process.cpuTime
        entry.diskIOBytes = process.diskIOBytes
        entries[process.id] = entry

        if isActive { return .active }
        guard entry.quiet >= policy.quietWindow, entry.quietSamples >= policy.quietSamples else { return .observing }
        let held = wokeAt.map { now.continuous - $0 < policy.wakeHold } ?? false
        return .quiet(idleFor: now.continuous - entry.idleSince, wakeHold: held)
    }

    /// Forget identities that are gone; a reused PID is a new identity anyway.
    public mutating func prune(keeping alive: Set<ProcessIdentity>) {
        entries = entries.filter { alive.contains($0.key) }
    }
}

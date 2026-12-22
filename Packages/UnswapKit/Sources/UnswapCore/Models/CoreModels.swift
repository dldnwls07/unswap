// Core judgement values. Core produces no user-facing text: UI maps codes to sentences.

public struct ToolID: RawRepresentable, Hashable, Sendable, Codable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let gradle = ToolID(rawValue: "gradle")
    public static let kotlinDaemon = ToolID(rawValue: "kotlin-daemon")
    public static let mcp = ToolID(rawValue: "mcp")
    public static let node = ToolID(rawValue: "node")
    public static let python = ToolID(rawValue: "python")
}

/// One observed fact about a process. `pointsToIdle == false` means "this is activity".
public struct Evidence: Hashable, Sendable, Codable {
    public enum Code: String, Hashable, Sendable, Codable {
        case clientConnections, workerChildren, cpuRate, diskIORate, listeningServer, orphaned
        /// A tool this one serves (Kotlin daemon → Gradle daemon) is active.
        case relatedToolActive
        /// Something this process launched is busy or cannot be checked; SIGTERM would reach it too.
        case launchedProcesses
    }

    public let code: Code
    public let pointsToIdle: Bool
    public let value: Double?

    public init(_ code: Code, pointsToIdle: Bool, value: Double? = nil) {
        self.code = code
        self.pointsToIdle = pointsToIdle
        self.value = value
    }
}

public enum ProcessState: Hashable, Sendable {
    case unknown
    case protected
    case active([Evidence])
    /// Matched and currently quiet, but the quiet window is not yet satisfied.
    case observing
    /// Quiet window satisfied. `candidate` is true when the rule could clean this exact
    /// version; it becomes `.safeToClean` once the idle threshold and wake hold pass.
    case idle(idleFor: Duration, candidate: Bool)
    case safeToClean(SafeCandidate)

    package var code: String {
        switch self {
        case .unknown: "unknown"
        case .protected: "protected"
        case .active: "active"
        case .observing: "observing"
        case .idle: "idle"
        case .safeToClean: "safeToClean"
        }
    }
}

public struct ProcessJudgment: Hashable, Sendable {
    public enum Verdict: String, Hashable, Sendable {
        case safeToClean
        case idleBelowThreshold
        case idleWakeHold
        case observing
        case active
        case detectOnlyActive
        case detectOnlyIdle
        case unsupportedVersion
        case protected
    }

    public let verdict: Verdict
    public let thresholdMinutes: Int?

    public init(verdict: Verdict, thresholdMinutes: Int? = nil) {
        self.verdict = verdict
        self.thresholdMinutes = thresholdMinutes
    }
}

// The only place a SafeCandidate can be made (Notion 02 · 구조 불변식 3).

public struct SafeCandidate: Hashable, Sendable {
    public let identity: ProcessIdentity
    public let tool: ToolID
    public let executablePath: String
    public let version: String
    public let plan: CleanupPlan
    public let idleFor: Duration
    public let evidence: [Evidence]

    fileprivate init(identity: ProcessIdentity, tool: ToolID, executablePath: String, version: String,
                     plan: CleanupPlan, idleFor: Duration, evidence: [Evidence]) {
        self.identity = identity
        self.tool = tool
        self.executablePath = executablePath
        self.version = version
        self.plan = plan
        self.idleFor = idleFor
        self.evidence = evidence
    }
}

public struct SafetyValidator: Sendable {
    public init() {}

    public func judge(
        _ process: ProcessSnapshot, matched: (rule: any ToolRule, match: ToolMatch)?,
        evidence: [Evidence], activity: Activity?, settings: CoreSettings
    ) -> ProcessState {
        guard let (rule, match) = matched, let activity, rule.id == match.tool,
              !settings.disabledRules.contains(match.tool) else { return .unknown }
        if settings.protectedIdentities.contains(process.id) || settings.protectedTools.contains(match.tool) {
            return .protected
        }
        let active = evidence.filter { !$0.pointsToIdle }
        guard active.isEmpty else { return .active(active) }

        switch activity {
        case .active: return .active(active)
        case .observing: return .observing
        case .quiet(let idleFor, let wakeHold):
            guard rule.support.allowsCleanup(version: match.version),
                  let version = match.version, let plan = rule.cleanupPlan(for: match)
            else { return .idle(idleFor: idleFor, candidate: false) }
            guard idleFor >= settings.idleThreshold, !wakeHold else { return .idle(idleFor: idleFor, candidate: true) }
            return .safeToClean(SafeCandidate(
                identity: process.id, tool: match.tool, executablePath: process.executablePath,
                version: version, plan: plan, idleFor: idleFor, evidence: evidence))
        }
    }

    public func judgment(
        _ process: ProcessSnapshot,
        matched: (rule: any ToolRule, match: ToolMatch)?,
        evidence: [Evidence],
        activity: Activity?,
        settings: CoreSettings
    ) -> ProcessJudgment? {
        guard let (rule, match) = matched, let activity, rule.id == match.tool,
              !settings.disabledRules.contains(match.tool) else { return nil }
        if settings.protectedIdentities.contains(process.id) || settings.protectedTools.contains(match.tool) {
            return ProcessJudgment(verdict: .protected)
        }
        let active = evidence.filter { !$0.pointsToIdle }
        let isActive = !active.isEmpty || activity == .active
        guard rule.support.isCleanupSupported else {
            return ProcessJudgment(verdict: isActive ? .detectOnlyActive : .detectOnlyIdle)
        }
        if isActive {
            return ProcessJudgment(verdict: .active)
        }

        switch activity {
        case .active:
            return ProcessJudgment(verdict: .active)
        case .observing:
            return ProcessJudgment(verdict: .observing)
        case .quiet(let idleFor, let wakeHold):
            guard rule.support.allowsCleanup(version: match.version),
                  match.version != nil,
                  rule.cleanupPlan(for: match) != nil else {
                return ProcessJudgment(verdict: .unsupportedVersion)
            }
            if wakeHold {
                return ProcessJudgment(verdict: .idleWakeHold)
            }
            if idleFor < settings.idleThreshold {
                return ProcessJudgment(
                    verdict: .idleBelowThreshold,
                    thresholdMinutes: max(1, Int(settings.idleThreshold / .seconds(60)))
                )
            }
            return ProcessJudgment(verdict: .safeToClean)
        }
    }

    /// Evaluates whether a quiet process is eligible for explicit manual cleanup (90s+ quiet window).
    public func manualCandidate(
        for process: ProcessSnapshot,
        matched: (rule: any ToolRule, match: ToolMatch)?,
        observed: (evidence: [Evidence], activity: Activity),
        settings: CoreSettings,
        in tree: ProcessTree
    ) -> SafeCandidate? {
        let (evidence, activity) = observed
        guard let (rule, match) = matched, rule.id == match.tool else { return nil }
        let isBlocked = settings.protectedIdentities.contains(process.id)
            || settings.protectedTools.contains(match.tool)
            || settings.disabledRules.contains(match.tool)
        guard !isBlocked, evidence.allSatisfy(\.pointsToIdle) else { return nil }

        guard case .quiet(let idleFor, let wakeHold) = activity,
              !wakeHold,
              let plan = rule.manualCleanupPlan(for: process, match: match, in: tree) else {
            return nil
        }

        return SafeCandidate(
            identity: process.id,
            tool: match.tool,
            executablePath: process.executablePath,
            version: match.version ?? "",
            plan: plan,
            idleFor: idleFor,
            evidence: evidence
        )
    }
}

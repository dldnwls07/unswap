// One scan: match → evidence → track → judge.

public struct Engine: Sendable {
    public let registry: RuleRegistry
    public private(set) var tracker: ActivityTracker
    public private(set) var manualCandidates: [ProcessIdentity: SafeCandidate] = [:]
    public private(set) var latestEvidence: [ProcessIdentity: [Evidence]] = [:]
    /// What each judged process was identified as in the last `evaluate`; disabled rules are left out.
    public private(set) var latestMatches: [ProcessIdentity: (match: ToolMatch, support: ToolSupport)] = [:]
    public private(set) var latestJudgments: [ProcessIdentity: ProcessJudgment] = [:]
    /// Judged processes whose launching app was seen running before and is gone now. Display only.
    public private(set) var latestLeftBehind: [ProcessIdentity: LeftBehind] = [:]
    private var launchMemory = LaunchMemory()
    private let validator = SafetyValidator()

    public init(registry: RuleRegistry = .standard, policy: IdlePolicy = IdlePolicy()) {
        self.registry = registry
        self.tracker = ActivityTracker(policy: policy)
    }

    /// Forgets all activity history so idle time restarts from the next observation.
    /// Used after scanning was paused: an unobserved gap must never count as idle.
    /// Launchers stay remembered: who started a process does not change while nobody looks.
    public mutating func resetActivity() {
        tracker = ActivityTracker(policy: tracker.policy)
        manualCandidates = [:]
        latestEvidence = [:]
        latestMatches = [:]
        latestJudgments = [:]
        latestLeftBehind = [:]
    }

    public mutating func scan(
        _ source: some ProcessSource, time: some TimeSource, settings: some SettingsSource
    ) async throws -> [ProcessIdentity: ProcessState] {
        let snapshots = try await source.snapshot(argvFor: registry.argvSelector)
        return evaluate(snapshots, at: time.now(), settings: settings.current())
    }

    public mutating func evaluate(
        _ snapshots: [ProcessSnapshot], at now: TimeReading, settings: CoreSettings
    ) -> [ProcessIdentity: ProcessState] {
        let tree = ProcessTree(snapshots)
        tracker.advance(to: now)
        // Disabled rules are still identified and tracked: a disabled Gradle daemon that is building
        // must keep the Kotlin daemon active. They are only left out of judgment.
        let matched = snapshots.compactMap { process in
            registry.match(process, in: tree).map { (process, $0.rule, $0.match) }
        }
        let tracker = self.tracker
        let rates = matched.map { process, _, _ in tracker.rateEvidence(for: process) }
        func evidence(_ activeTools: Set<ToolID>) -> [[Evidence]] {
            let ctx = RuleContext(tree: tree, activeTools: activeTools)
            return zip(matched, rates).map { entry, rate in
                rate + entry.1.evidence(for: entry.0, ctx: ctx)
            }
        }
        // ponytail: two passes resolve one level of cross-tool dependency (Kotlin → Gradle).
        let firstPass = evidence([])
        let activeTools = Set(zip(matched, firstPass).filter { $1.contains { !$0.pointsToIdle } }.map { $0.0.1.id })
        let finalEvidence = activeTools.isEmpty ? firstPass : evidence(activeTools)

        var states = Dictionary(
            snapshots.map { ($0.id, ProcessState.unknown) }, uniquingKeysWith: { first, _ in first })
        var observed: [ProcessIdentity: (evidence: [Evidence], activity: Activity)] = [:]
        latestEvidence.removeAll(keepingCapacity: true)
        latestMatches.removeAll(keepingCapacity: true)
        latestJudgments.removeAll(keepingCapacity: true)
        latestLeftBehind.removeAll(keepingCapacity: true)
        for ((process, rule, match), evidence) in zip(matched, finalEvidence) {
            let activity = self.tracker.record(process, evidence: evidence)
            let leftBehind = launchMemory.observe(process, in: tree, atWall: now.wall)
            observed[process.id] = (evidence, activity)
            guard !settings.disabledRules.contains(rule.id) else { continue }
            latestEvidence[process.id] = evidence
            latestMatches[process.id] = (match, rule.support)
            latestLeftBehind[process.id] = leftBehind
            states[process.id] = validator.judge(process, matched: (rule, match), evidence: evidence,
                                                 activity: activity, settings: settings)
            if let judgment = validator.judgment(process, matched: (rule, match), evidence: evidence,
                                                 activity: activity, settings: settings) {
                latestJudgments[process.id] = judgment
            }
        }
        manualCandidates = manualCandidates(
            matched.map { ($0, (rule: $1, match: $2)) }, observed: observed, in: tree, settings: settings)
        let alive = Set(matched.map(\.0.id))
        self.tracker.prune(keeping: alive)
        launchMemory.prune(keeping: alive)
        return states
    }
    /// Processes the user may stop by hand. A detect-only one also needs everything it launched to be quiet; that
    /// includes processes of disabled rules, which are observed but not judged.
    private func manualCandidates(
        _ matched: [(ProcessSnapshot, (rule: any ToolRule, match: ToolMatch))],
        observed: [ProcessIdentity: (evidence: [Evidence], activity: Activity)],
        in tree: ProcessTree, settings: CoreSettings
    ) -> [ProcessIdentity: SafeCandidate] {
        func isQuiet(_ process: ProcessSnapshot) -> Bool {
            guard let (evidence, activity) = observed[process.id], case .quiet = activity else { return false }
            return evidence.allSatisfy(\.pointsToIdle)
        }
        let toolByID = Dictionary(matched.map { ($0.0.id, $0.1.rule.id) }, uniquingKeysWith: { first, _ in first })
        func isProtected(_ process: ProcessSnapshot) -> Bool {
            settings.protectedIdentities.contains(process.id)
                || toolByID[process.id].map(settings.protectedTools.contains) == true
        }
        var candidates: [ProcessIdentity: SafeCandidate] = [:]
        for (process, (rule, match)) in matched {
            guard let seen = observed[process.id],
                  let candidate = validator.manualCandidate(
                    for: process, matched: (rule, match), observed: seen, settings: settings, in: tree),
                  rule.support.isCleanupSupported || tree.launchedProcessesAreQuiet(
                    process.id.pid,
                    devServers: rule.mayStopDevServers(with: process, in: tree),
                    isProtected: isProtected,
                    isQuiet: isQuiet)
            else { continue }
            candidates[process.id] = candidate
        }
        return candidates
    }
}

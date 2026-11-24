// One scan: match → evidence → track → judge.

public struct Engine: Sendable {
    public let registry: RuleRegistry
    public private(set) var tracker: ActivityTracker
    private let validator = SafetyValidator()

    public init(registry: RuleRegistry = .standard, policy: IdlePolicy = IdlePolicy()) {
        self.registry = registry
        self.tracker = ActivityTracker(policy: policy)
    }

    public mutating func scan(
        _ source: some ProcessSource, time: some TimeSource, settings: some SettingsSource
    ) async throws -> [ProcessIdentity: ProcessState] {
        let snapshots = try await source.snapshot(argvFor: registry.argvExecutableNames)
        return evaluate(snapshots, at: time.now(), settings: settings.current())
    }

    public mutating func evaluate(
        _ snapshots: [ProcessSnapshot], at now: TimeReading, settings: CoreSettings
    ) -> [ProcessIdentity: ProcessState] {
        let tree = ProcessTree(snapshots)
        tracker.advance(to: now)
        let matched = snapshots.compactMap { s in
            registry.match(s, in: tree, disabled: settings.disabledRules).map { (s, $0.rule, $0.match) }
        }
        let tracker = self.tracker
        func evidence(_ activeTools: Set<ToolID>) -> [[Evidence]] {
            let ctx = RuleContext(tree: tree, activeTools: activeTools)
            return matched.map { s, rule, _ in tracker.rateEvidence(for: s) + rule.evidence(for: s, ctx: ctx) }
        }
        // ponytail: two passes resolve one level of cross-tool dependency (Kotlin → Gradle).
        let firstPass = evidence([])
        let activeTools = Set(zip(matched, firstPass).filter { $1.contains { !$0.pointsToIdle } }.map { $0.0.1.id })
        let finalEvidence = evidence(activeTools)

        var states = Dictionary(snapshots.map { ($0.id, ProcessState.unknown) }, uniquingKeysWith: { a, _ in a })
        for ((s, rule, match), ev) in zip(matched, finalEvidence) {
            let activity = self.tracker.record(s, evidence: ev)
            states[s.id] = validator.judge(s, rule: rule, match: match, evidence: ev, activity: activity,
                                           settings: settings)
        }
        self.tracker.prune(keeping: Set(matched.map(\.0.id)))
        return states
    }
}

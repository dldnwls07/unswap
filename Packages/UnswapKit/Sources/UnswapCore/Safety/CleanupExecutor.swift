// Revalidation token and executor: RevalidatedTarget can only be built here.

public struct RevalidatedTarget: Hashable, Sendable {
    public let identity: ProcessIdentity
    public let tool: ToolID
    public let executablePath: String
    public let plan: CleanupPlan

    fileprivate init(
        identity: ProcessIdentity,
        tool: ToolID,
        executablePath: String,
        plan: CleanupPlan
    ) {
        self.identity = identity
        self.tool = tool
        self.executablePath = executablePath
        self.plan = plan
    }
}

public enum SkipReason: Hashable, Sendable {
    case systemProcess
    case selfProcess
    case processExited
    case executableChanged
    case protected
    case identityChanged
    case becameActive([Evidence])
    case observationStale
}

public enum CleanupResult: Hashable, Sendable {
    case exited(ProcessIdentity, ToolID)
    case alreadyExited(ProcessIdentity, ToolID)
    case timedOut(ProcessIdentity, ToolID)
    case skipped(ProcessIdentity, ToolID, SkipReason)
    case failed(ProcessIdentity, ToolID, String)
}

public struct CleanupExecutor: Sendable {
    public let source: any ProcessSource
    public let terminator: any ProcessTerminator
    public let time: any TimeSource
    public let registry: RuleRegistry
    public let policy: IdlePolicy
    public let ownPID: PID
    public let sleeper: @Sendable (Duration) async throws -> Void

    public init(
        source: any ProcessSource,
        terminator: any ProcessTerminator,
        time: any TimeSource,
        registry: RuleRegistry = .standard,
        policy: IdlePolicy = IdlePolicy(),
        ownPID: PID,
        sleeper: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.source = source
        self.terminator = terminator
        self.time = time
        self.registry = registry
        self.policy = policy
        self.ownPID = ownPID
        self.sleeper = sleeper
    }

    /// `observation` is the scan the candidates were judged on; revalidation measures CPU and disk use
    /// since then, so it is required.
    public func executeBatch(
        _ candidates: [SafeCandidate],
        since observation: ScanObservation,
        settings: some SettingsSource
    ) async -> [CleanupResult] {
        var seen: Set<ProcessIdentity> = []
        let unique = candidates.filter { seen.insert($0.identity).inserted }
        let ordered = unique.sorted { lhs, rhs in
            let leftOrder = planOrder(lhs.plan)
            let rightOrder = planOrder(rhs.plan)
            if leftOrder != rightOrder { return leftOrder < rightOrder }
            return lhs.identity.pid < rhs.identity.pid
        }

        var results: [CleanupResult] = []
        results.reserveCapacity(ordered.count)
        for candidate in ordered {
            guard !Task.isCancelled else { break }
            let result = await execute(
                candidate, since: observation, settings: settings
            )
            results.append(result)
        }
        return results
    }

    public func execute(
        _ candidate: SafeCandidate,
        since observation: ScanObservation,
        settings: some SettingsSource
    ) async -> CleanupResult {
        let initialSettings = settings.current()
        if let earlySkip = preScanRejection(for: candidate, settings: initialSettings) {
            return .skipped(candidate.identity, candidate.tool, earlySkip)
        }
        do {
            try await widenRateWindow(since: observation.time)
        } catch is CancellationError {
            return .failed(candidate.identity, candidate.tool, "cancelled")
        } catch {
            return .failed(candidate.identity, candidate.tool, error.localizedDescription)
        }
        // Read now, not when a batch started: protecting a tool during Gradle's grace must spare Kotlin.
        let settings = settings.current()
        if let earlySkip = preScanRejection(for: candidate, settings: settings) {
            return .skipped(candidate.identity, candidate.tool, earlySkip)
        }

        let snapshots: [ProcessSnapshot]
        do {
            snapshots = try await source.snapshot(argvFor: registry.argvSelector)
        } catch {
            return .failed(candidate.identity, candidate.tool, error.localizedDescription)
        }
        let context = RevalidationContext(
            snapshots: snapshots,
            baselines: observation.byID,
            baselineTime: observation.time,
            now: time.now(),
            settings: settings
        )

        let target: RevalidatedTarget
        switch revalidate(candidate: candidate, context: context) {
        case .revalidated(let validTarget):
            target = validTarget
        case .skip(let reason):
            return .skipped(candidate.identity, candidate.tool, reason)
        }

        let grace: Duration
        switch target.plan {
        case .terminate(let plannedGrace, _):
            grace = plannedGrace
        }
        return mapOutcome(await terminator.terminate(target, grace: grace), for: target)
    }

    private func mapOutcome(_ outcome: TerminationOutcome, for target: RevalidatedTarget) -> CleanupResult {
        switch outcome {
        case .exited: .exited(target.identity, target.tool)
        case .alreadyExited: .alreadyExited(target.identity, target.tool)
        case .timedOut: .timedOut(target.identity, target.tool)
        case .failed(let message): .failed(target.identity, target.tool, message)
        }
    }

    private struct RevalidationContext {
        let snapshots: [ProcessSnapshot]
        let tree: ProcessTree
        let baselines: [ProcessIdentity: ProcessSnapshot]
        let baselineTime: TimeReading
        let now: TimeReading
        let settings: CoreSettings

        init(
            snapshots: [ProcessSnapshot],
            baselines: [ProcessIdentity: ProcessSnapshot],
            baselineTime: TimeReading,
            now: TimeReading,
            settings: CoreSettings
        ) {
            self.snapshots = snapshots
            self.tree = ProcessTree(snapshots)
            self.baselines = baselines
            self.baselineTime = baselineTime
            self.now = now
            self.settings = settings
        }
    }

    private enum RevalidationOutcome {
        case revalidated(RevalidatedTarget)
        case skip(SkipReason)
    }

    private func preScanRejection(for candidate: SafeCandidate, settings: CoreSettings) -> SkipReason? {
        guard candidate.identity.pid > 1 else { return .systemProcess }
        guard candidate.identity.pid != ownPID else { return .selfProcess }
        let isProtected = settings.protectedIdentities.contains(candidate.identity)
            || settings.protectedTools.contains(candidate.tool)
            || settings.disabledRules.contains(candidate.tool)
        return isProtected ? .protected : nil
    }

    private func revalidate(candidate: SafeCandidate, context: RevalidationContext) -> RevalidationOutcome {
        guard let live = context.snapshots.first(where: { $0.id == candidate.identity }) else {
            return .skip(.processExited)
        }
        guard live.executablePath == candidate.executablePath else {
            return .skip(.executableChanged)
        }

        guard let (liveRule, liveMatch) = registry.match(
            live, in: context.tree, disabled: context.settings.disabledRules
        ),
              liveMatch.tool == candidate.tool,
              let refreshedPlan = liveRule.manualCleanupPlan(for: live, match: liveMatch, in: context.tree) else {
            return .skip(.identityChanged)
        }

        let wallGap = context.now.continuous - context.baselineTime.continuous
        let awakeGap = context.now.suspending - context.baselineTime.suspending
        if wallGap - awakeGap >= policy.sleepDetection || wallGap > policy.maxGap {
            return .skip(.observationStale)
        }

        let activeTools = detectActiveTools(in: context)
        let finalContext = RuleContext(tree: context.tree, activeTools: activeTools)
        // Without its own baseline, or with no awake time since it, the candidate's CPU and disk use
        // cannot be shown quiet, so it is not idle.
        let measurable = context.baselines[live.id] != nil && context.now.suspending > context.baselineTime.suspending
        let rates = measurable ? rateEvidence(for: live, in: context) : [Evidence(.cpuRate, pointsToIdle: false)]
        let liveEvidence = rates + liveRule.evidence(for: live, ctx: finalContext)
        let active = liveEvidence.filter { !$0.pointsToIdle }
        guard active.isEmpty else {
            return .skip(.becameActive(active))
        }
        if !liveRule.support.isCleanupSupported,
           let skip = launchedProcessSkip(for: live, rule: liveRule, context: context,
                                          finalContext: finalContext, measurable: measurable) {
            return .skip(skip)
        }

        let target = RevalidatedTarget(
            identity: live.id,
            tool: liveMatch.tool,
            executablePath: live.executablePath,
            plan: refreshedPlan
        )
        return .revalidated(target)
    }

    private func launchedProcessSkip(
        for live: ProcessSnapshot, rule liveRule: any ToolRule,
        context: RevalidationContext, finalContext: RuleContext, measurable: Bool
    ) -> SkipReason? {
        guard let launched = context.tree.descendants(of: live.id.pid) else {
            return .becameActive([Evidence(.launchedProcesses, pointsToIdle: false)])
        }
        let hasProtected = launched.contains { child in
            context.settings.protectedIdentities.contains(child.id)
                || registry.match(child, in: context.tree).map { context.settings.protectedTools.contains($0.rule.id) }
                    == true
        }
        guard !hasProtected else { return .protected }
        let launchedQuiet = context.tree.launchedProcessesAreQuiet(
            live.id.pid, devServers: liveRule.mayStopDevServers(with: live, in: context.tree)
        ) { child in
            guard measurable, context.baselines[child.id] != nil,
                  let (childRule, _) = registry.match(child, in: context.tree) else { return false }
            return (rateEvidence(for: child, in: context) + childRule.evidence(for: child, ctx: finalContext))
                .allSatisfy(\.pointsToIdle)
        }
        return launchedQuiet ? nil : .becameActive([Evidence(.launchedProcesses, pointsToIdle: false)])
    }

    private func detectActiveTools(in context: RevalidationContext) -> Set<ToolID> {
        let ruleContext = RuleContext(tree: context.tree)
        var activeTools: Set<ToolID> = []
        // Disabled rules still count here, as in Engine: a busy Gradle daemon blocks Kotlin either way.
        for process in context.snapshots {
            guard let (rule, _) = registry.match(process, in: context.tree) else { continue }
            if rule.id == .gradle {
                let hasBaseline = context.baselines[process.id] != nil
                let awake = context.now.suspending - context.baselineTime.suspending
                if !hasBaseline || awake <= .zero {
                    activeTools.insert(.gradle)
                    continue
                }
            }
            let evidence = rateEvidence(for: process, in: context) + rule.evidence(for: process, ctx: ruleContext)
            if evidence.contains(where: { !$0.pointsToIdle }) {
                activeTools.insert(rule.id)
            }
        }
        return activeTools
    }

    private func rateEvidence(for process: ProcessSnapshot, in context: RevalidationContext) -> [Evidence] {
        guard let baseline = context.baselines[process.id] else { return [] }
        let awake = context.now.suspending - context.baselineTime.suspending
        guard awake > .zero else { return [] }
        let cpu = process.cpuTime > baseline.cpuTime ? (process.cpuTime - baseline.cpuTime) / awake * 100 : 0
        let ioBytes = process.diskIOBytes > baseline.diskIOBytes
            ? Double(process.diskIOBytes - baseline.diskIOBytes) : 0
        let disk = ioBytes / (awake / .seconds(60))
        return [
            Evidence(.cpuRate, pointsToIdle: cpu < policy.cpuPercent, value: cpu),
            Evidence(.diskIORate, pointsToIdle: disk < policy.diskBytesPerMinute, value: disk)
        ]
    }

    /// A click or auto batch right after a scan leaves a window of milliseconds; wait until it is long enough.
    private func widenRateWindow(since baselineTime: TimeReading) async throws {
        try Task.checkCancellation()
        let window = time.now().suspending - baselineTime.suspending
        if window < policy.minRateWindow {
            try await sleeper(policy.minRateWindow - window)
        }
    }

    private func planOrder(_ plan: CleanupPlan) -> Int {
        switch plan {
        case .terminate(_, let order):
            return order
        }
    }
}

/// One scan's snapshots and the moment it was taken, kept together so revalidation never measures
/// activity against snapshots from one scan and a time from another.
public struct ScanObservation: Sendable {
    public let snapshots: [ProcessSnapshot]
    public let time: TimeReading
    public let byID: [ProcessIdentity: ProcessSnapshot]

    public init(snapshots: [ProcessSnapshot], time: TimeReading) {
        self.snapshots = snapshots
        self.time = time
        self.byID = Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

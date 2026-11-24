import Darwin
import Foundation
import UnswapCore
import UnswapSystem

struct ProcessDiagnosis {
    let match: ToolMatch
    let support: ToolSupport
    let state: ProcessState
    let evidence: [Evidence]

    var toolName: String {
        match.tool == .kotlinDaemon ? "kotlin" : match.tool.rawValue
    }
}

struct ScanSample {
    let tree: ProcessTree
    let baseline: [ProcessIdentity: ProcessSnapshot]
    let capturedAt: Date
    let wallSec: Double
    let awakeSec: Double
    let diagnoses: [ProcessIdentity: ProcessDiagnosis]

    static func take(interval: Double, raw: Bool = false, all: Bool = false) async throws -> ScanSample {
        let source = LibprocSource()
        var engine = Engine()
        let registry = engine.registry
        let settings = CoreSettings()
        func needsArguments(_ name: String) -> Bool {
            !registry.rules(forExecutable: name).isEmpty
        }

        let start = readTime()
        let first = try await source.snapshot(collectArguments: needsArguments)
        _ = engine.evaluate(first, at: start, settings: settings)
        try await Task.sleep(for: .seconds(interval), tolerance: .zero)

        let end = readTime()
        let second = try await source.snapshot { needsArguments($0) || (raw && (all || isCandidate($0))) }
        let tree = ProcessTree(second)
        var tracker = engine.tracker
        tracker.advance(to: end)
        let states = engine.evaluate(second, at: end, settings: settings)
        return ScanSample(
            tree: tree,
            baseline: Dictionary(uniqueKeysWithValues: first.map { ($0.id, $0) }),
            capturedAt: Date(timeIntervalSince1970: end.wall / .seconds(1)),
            wallSec: (end.continuous - start.continuous) / .seconds(1),
            awakeSec: (end.suspending - start.suspending) / .seconds(1),
            diagnoses: diagnoses(in: tree, registry: registry, tracker: tracker, states: states)
        )
    }

    private static func readTime() -> TimeReading {
        TimeReading(
            wall: .seconds(Date().timeIntervalSince1970),
            continuous: .nanoseconds(MachTime.nanoseconds(forTicks: mach_continuous_time())),
            suspending: .nanoseconds(MachTime.nanoseconds(forTicks: mach_absolute_time()))
        )
    }

    private static func diagnoses(
        in tree: ProcessTree, registry: RuleRegistry, tracker: ActivityTracker,
        states: [ProcessIdentity: ProcessState]
    ) -> [ProcessIdentity: ProcessDiagnosis] {
        let matches = tree.processes.values.compactMap { process in
            registry.match(process, in: tree).map { (process, $0.rule, $0.match, tracker.rateEvidence(for: process)) }
        }
        // Engine returns states. Read the same evidence for diagnostics, including quiet signals.
        let firstContext = RuleContext(tree: tree)
        let activeTools = Set(matches.compactMap { process, rule, _, rates in
            (rates + rule.evidence(for: process, ctx: firstContext)).contains { !$0.pointsToIdle } ? rule.id : nil
        })
        let context = RuleContext(tree: tree, activeTools: activeTools)
        return Dictionary(uniqueKeysWithValues: matches.map { process, rule, match, rates in
            let diagnosis = ProcessDiagnosis(
                match: match,
                support: rule.support,
                state: states[process.id] ?? .unknown,
                evidence: rates + rule.evidence(for: process, ctx: context)
            )
            return (process.id, diagnosis)
        })
    }
}

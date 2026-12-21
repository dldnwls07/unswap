import Foundation
import UnswapCore

package struct ProcessDiagnosis: Sendable {
    package let match: ToolMatch
    package let support: ToolSupport
    package let state: ProcessState
    package let evidence: [Evidence]

    package var toolName: String { match.tool.cliName }
}

extension ToolID {
    /// The short name CLI output uses (`kotlin`, not `kotlinDaemon`).
    package var cliName: String { self == .kotlinDaemon ? "kotlin" : rawValue }
}

package struct ScanSample: Sendable {
    package let tree: ProcessTree
    let baseline: [ProcessIdentity: ProcessSnapshot]
    let capturedAt: Date
    let wallSec: Double
    let awakeSec: Double
    package let diagnoses: [ProcessIdentity: ProcessDiagnosis]

    static func indexByIdentity(_ snapshots: [ProcessSnapshot]) -> [ProcessIdentity: ProcessSnapshot] {
        Dictionary(snapshots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    package static func take(
        interval: Double, raw: Bool = false, all: Bool = false, settings: CoreSettings = SettingsStore().current()
    ) async throws -> ScanSample {
        let source = LibprocSource()
        let time = SystemTimeSource()
        var engine = Engine()
        let registry = engine.registry
        let needsArguments = registry.argvSelector.matches

        let start = time.now()
        let first = try await source.snapshot(collectArguments: needsArguments)
        _ = engine.evaluate(first, at: start, settings: settings)
        try await Task.sleep(for: .seconds(interval), tolerance: .zero)

        let end = time.now()
        let second = try await source.snapshot(
            collectArguments: { needsArguments($0) || (raw && all) },
            collectSockets: { needsArguments($0) || all }
        )
        let tree = ProcessTree(second)
        let states = engine.evaluate(second, at: end, settings: settings)
        return ScanSample(
            tree: tree,
            baseline: Self.indexByIdentity(first),
            capturedAt: Date(timeIntervalSince1970: end.wall / .seconds(1)),
            wallSec: (end.continuous - start.continuous) / .seconds(1),
            awakeSec: (end.suspending - start.suspending) / .seconds(1),
            // The engine's own matches and evidence, so `explain` shows exactly what was judged.
            diagnoses: Dictionary(uniqueKeysWithValues: engine.latestMatches.map { id, matched in
                (id, ProcessDiagnosis(
                    match: matched.match, support: matched.support, state: states[id] ?? .unknown,
                    evidence: engine.latestEvidence[id] ?? []
                ))
            })
        )
    }
}

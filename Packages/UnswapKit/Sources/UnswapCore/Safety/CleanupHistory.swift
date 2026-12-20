// Privacy-safe cleanup measurement and history models + recorder. Never stores paths or argv.

/// Final disposition recorded for a cleanup attempt.
public enum CleanupHistoryOutcome: String, Codable, Hashable, Sendable {
    case exited
    case alreadyExited
    case timedOut
    case skipped
    case failed
}

extension CleanupResult {
    public var identity: ProcessIdentity {
        switch self {
        case .exited(let id, _), .alreadyExited(let id, _), .timedOut(let id, _), .skipped(let id, _, _),
             .failed(let id, _, _): id
        }
    }

    public var tool: ToolID {
        switch self {
        case .exited(_, let tool), .alreadyExited(_, let tool), .timedOut(_, let tool), .skipped(_, let tool, _),
             .failed(_, let tool, _): tool
        }
    }

    public var outcome: CleanupHistoryOutcome {
        switch self {
        case .exited: .exited
        case .alreadyExited: .alreadyExited
        case .timedOut: .timedOut
        case .skipped: .skipped
        case .failed: .failed
        }
    }
}

/// Privacy-safe identity metadata for a process targeted by cleanup.
public struct CleanupHistoryProcess: Codable, Hashable, Sendable {
    public let pid: PID
    public let startMicros: UInt64
    public let tool: ToolID
    public let beforeMemoryBytes: UInt64?

    public init(pid: PID, startMicros: UInt64, tool: ToolID, beforeMemoryBytes: UInt64?) {
        self.pid = pid
        self.startMicros = startMicros
        self.tool = tool
        self.beforeMemoryBytes = beforeMemoryBytes
    }
}

/// Post-cleanup observation taken after the quiet delay when a process exited.
public struct CleanupHistoryMeasurement: Codable, Hashable, Sendable {
    public let reclaimedMemoryBytes: UInt64?
    public let respawned: Bool
    public let measuredAfterSeconds: Int?

    public init(reclaimedMemoryBytes: UInt64?, respawned: Bool, measuredAfterSeconds: Int?) {
        self.reclaimedMemoryBytes = reclaimedMemoryBytes
        self.respawned = respawned
        self.measuredAfterSeconds = measuredAfterSeconds
    }
}

/// Single JSONL-serializable cleanup record without paths, working directories, or CLI arguments.
public struct CleanupHistoryEntry: Codable, Hashable, Sendable, Identifiable {
    public let schemaVersion: Int
    public let recordedAtEpochSeconds: Int64
    public let process: CleanupHistoryProcess
    public let outcome: CleanupHistoryOutcome
    public let skipReasonCode: String?
    public let measurement: CleanupHistoryMeasurement?

    public var id: String { "\(recordedAtEpochSeconds)-\(process.pid)-\(process.startMicros)" }
    public var pid: PID { process.pid }
    public var startMicros: UInt64 { process.startMicros }
    public var tool: ToolID { process.tool }
    public var beforeMemoryBytes: UInt64? { process.beforeMemoryBytes }
    public var reclaimedMemoryBytes: UInt64? { measurement?.reclaimedMemoryBytes }
    public var respawned: Bool { measurement?.respawned ?? false }
    public var measuredAfterSeconds: Int? { measurement?.measuredAfterSeconds }

    public init(
        recordedAtEpochSeconds: Int64,
        process: CleanupHistoryProcess,
        outcome: CleanupHistoryOutcome,
        skipReasonCode: String? = nil,
        measurement: CleanupHistoryMeasurement? = nil
    ) {
        self.schemaVersion = 1
        self.recordedAtEpochSeconds = recordedAtEpochSeconds
        self.process = process
        self.outcome = outcome
        self.skipReasonCode = skipReasonCode
        self.measurement = measurement
    }
}

/// Persistent storage port for cleanup history entries.
public protocol HistoryStore: Sendable {
    func append(_ entry: CleanupHistoryEntry) async throws
    func recent(limit: Int) async throws -> [CleanupHistoryEntry]
}

/// Measures reclaimed memory and respawn behavior after cleanup and records an entry to `HistoryStore`.
public struct CleanupRecorder: Sendable {
    public let source: any ProcessSource
    public let time: any TimeSource
    public let history: any HistoryStore
    public let registry: RuleRegistry
    public let sleeper: @Sendable (Duration) async throws -> Void

    public init(
        source: any ProcessSource,
        time: any TimeSource,
        history: any HistoryStore,
        registry: RuleRegistry = .standard,
        sleeper: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.source = source
        self.time = time
        self.history = history
        self.registry = registry
        self.sleeper = sleeper
    }

    public func measureAndRecord(
        result: CleanupResult,
        beforeSnapshots: [ProcessSnapshot],
        settings: CoreSettings,
        measureDelay: Duration = .seconds(10)
    ) async -> CleanupHistoryEntry {
        let entries = await measureAndRecordBatch(
            results: [result],
            beforeSnapshots: beforeSnapshots,
            settings: settings,
            measureDelay: measureDelay
        )
        return entries[0]
    }

    public func measureAndRecordBatch(
        results: [CleanupResult],
        beforeSnapshots: [ProcessSnapshot],
        settings: CoreSettings,
        measureDelay: Duration = .seconds(10)
    ) async -> [CleanupHistoryEntry] {
        await recordBatch(
            results: results, beforeSnapshots: beforeSnapshots, settings: settings, measureDelay: measureDelay
        ).entries
    }

    /// Like `measureAndRecordBatch`, and also says whether any entry failed to save. A failed write never
    /// undoes or blocks the cleanup itself, but the caller should tell the user the record is missing.
    public func recordBatch(
        results: [CleanupResult],
        beforeSnapshots: [ProcessSnapshot],
        settings: CoreSettings,
        measureDelay: Duration = .seconds(10)
    ) async -> (entries: [CleanupHistoryEntry], writeError: (any Error)?) {
        guard !results.isEmpty else { return ([], nil) }
        let classified = results.map(classifyResult)
        let needsMeasure = classified.contains { $0.outcome == .exited || $0.outcome == .alreadyExited }

        var afterSnapshots: [ProcessSnapshot]?
        if needsMeasure {
            if measureDelay > .zero {
                try? await sleeper(measureDelay)
            }
            if !Task.isCancelled {
                afterSnapshots = try? await source.snapshot(argvFor: registry.argvSelector)
            }
        }

        let recordedAt = Int64(time.now().wall / .seconds(1))
        let delaySeconds = max(0, Int(measureDelay / .seconds(1)))
        let context = BatchRecordContext(
            beforeSnapshots: beforeSnapshots,
            afterSnapshots: afterSnapshots,
            afterTree: afterSnapshots.map(ProcessTree.init),
            batchTargetIDs: Set(classified.map(\.identity)),
            settings: settings,
            recordedAt: recordedAt,
            delaySeconds: delaySeconds
        )

        var entries: [CleanupHistoryEntry] = []
        entries.reserveCapacity(classified.count)
        // One new daemon replaces one cleaned daemon: each exited entry takes at most one respawn of its tool,
        // and the last one also takes any extra, so no respawn goes uncharged.
        var chargedRespawns: Set<ProcessIdentity> = []
        var writeError: (any Error)?
        let lastExitedIndexByTool = Dictionary(
            classified.indices.filter { [.exited, .alreadyExited].contains(classified[$0].outcome) }
                .map { (classified[$0].tool, $0) },
            uniquingKeysWith: { max($0, $1) }
        )
        for (index, item) in classified.enumerated() {
            let entry = buildEntry(
                for: item, context: context, chargedRespawns: &chargedRespawns,
                takesRemainingRespawns: lastExitedIndexByTool[item.tool] == index
            )
            do {
                try await history.append(entry)
            } catch {
                writeError = writeError ?? error
            }
            entries.append(entry)
        }
        return (entries, writeError)
    }

    private struct BatchRecordContext {
        let beforeSnapshots: [ProcessSnapshot]
        let afterSnapshots: [ProcessSnapshot]?
        let afterTree: ProcessTree?
        let batchTargetIDs: Set<ProcessIdentity>
        let settings: CoreSettings
        let recordedAt: Int64
        let delaySeconds: Int
    }

    private func buildEntry(
        for parsed: ClassifiedResult,
        context: BatchRecordContext,
        chargedRespawns: inout Set<ProcessIdentity>,
        takesRemainingRespawns: Bool
    ) -> CleanupHistoryEntry {
        let beforeMemoryBytes = context.beforeSnapshots.first { $0.id == parsed.identity }?.physFootprint
        var measurement: CleanupHistoryMeasurement?
        let exited = parsed.outcome == .exited || parsed.outcome == .alreadyExited
        if exited,
           let afterSnapshots = context.afterSnapshots,
           let afterTree = context.afterTree {
            let preExisting = matchingToolIDs(
                in: context.beforeSnapshots,
                tool: parsed.tool,
                settings: context.settings
            )
            let excludedIDs = preExisting.union(context.batchTargetIDs).union([parsed.identity]).union(chargedRespawns)
            let candidates = afterSnapshots.filter { snapshot in
                guard !excludedIDs.contains(snapshot.id) else { return false }
                return registry.match(
                    snapshot,
                    in: afterTree,
                    disabled: context.settings.disabledRules
                )?.match.tool == parsed.tool
            }
            let respawnedMatches = takesRemainingRespawns ? candidates : Array(candidates.prefix(1))
            chargedRespawns.formUnion(respawnedMatches.map(\.id))
            let reclaimed: UInt64? = beforeMemoryBytes.map { before in
                let respawnBytes = respawnedMatches.reduce(UInt64(0)) { $0 &+ $1.physFootprint }
                return before > respawnBytes ? before - respawnBytes : 0
            }
            measurement = CleanupHistoryMeasurement(
                reclaimedMemoryBytes: reclaimed,
                respawned: !respawnedMatches.isEmpty,
                measuredAfterSeconds: context.delaySeconds
            )
        }

        return CleanupHistoryEntry(
            recordedAtEpochSeconds: context.recordedAt,
            process: CleanupHistoryProcess(
                pid: parsed.identity.pid,
                startMicros: parsed.identity.startMicros,
                tool: parsed.tool,
                beforeMemoryBytes: beforeMemoryBytes
            ),
            outcome: parsed.outcome,
            skipReasonCode: parsed.skipReasonCode,
            measurement: measurement
        )
    }

    private func matchingToolIDs(
        in snapshots: [ProcessSnapshot],
        tool: ToolID,
        settings: CoreSettings
    ) -> Set<ProcessIdentity> {
        let tree = ProcessTree(snapshots)
        return Set(snapshots.compactMap { snapshot in
            let matchTool = registry.match(
                snapshot,
                in: tree,
                disabled: settings.disabledRules
            )?.match.tool
            return matchTool == tool ? snapshot.id : nil
        })
    }

    private struct ClassifiedResult {
        let identity: ProcessIdentity
        let tool: ToolID
        let outcome: CleanupHistoryOutcome
        let skipReasonCode: String?
    }

    private func classifyResult(_ result: CleanupResult) -> ClassifiedResult {
        var code: String?
        if case .skipped(_, _, let reason) = result { code = skipCode(for: reason) }
        return ClassifiedResult(
            identity: result.identity, tool: result.tool, outcome: result.outcome, skipReasonCode: code
        )
    }

    private func skipCode(for reason: SkipReason) -> String {
        switch reason {
        case .systemProcess: "systemProcess"
        case .selfProcess: "selfProcess"
        case .processExited: "processExited"
        case .executableChanged: "executableChanged"
        case .protected: "protected"
        case .identityChanged: "identityChanged"
        case .becameActive: "becameActive"
        }
    }
}

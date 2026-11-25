// Privacy-safe cleanup measurement and history models + recorder. Never stores paths or argv.

/// Final disposition recorded for a cleanup attempt.
public enum CleanupHistoryOutcome: String, Codable, Hashable, Sendable {
    case exited
    case alreadyExited
    case timedOut
    case skipped
    case failed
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
        let parsed = classifyResult(result)
        let beforeMemoryBytes = beforeSnapshots.first { $0.id == parsed.identity }?.physFootprint
        let preExistingSameToolIDs = matchingToolIDs(
            in: beforeSnapshots,
            tool: parsed.tool,
            settings: settings
        )

        var measurement: CleanupHistoryMeasurement?
        if parsed.outcome == .exited || parsed.outcome == .alreadyExited {
            measurement = await measurePostCleanup(
                targetIdentity: parsed.identity,
                tool: parsed.tool,
                beforeMemoryBytes: beforeMemoryBytes,
                context: MeasurementContext(
                    preExistingSameToolIDs: preExistingSameToolIDs,
                    settings: settings,
                    measureDelay: measureDelay
                )
            )
        }

        let entry = CleanupHistoryEntry(
            recordedAtEpochSeconds: Int64(time.now().wall / .seconds(1)),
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
        try? await history.append(entry)
        return entry
    }

    private struct MeasurementContext {
        let preExistingSameToolIDs: Set<ProcessIdentity>
        let settings: CoreSettings
        let measureDelay: Duration
    }

    private func measurePostCleanup(
        targetIdentity: ProcessIdentity,
        tool: ToolID,
        beforeMemoryBytes: UInt64?,
        context: MeasurementContext
    ) async -> CleanupHistoryMeasurement? {
        if context.measureDelay > .zero {
            try? await sleeper(context.measureDelay)
        }
        guard !Task.isCancelled else { return nil }
        guard let afterSnapshots = try? await source.snapshot(argvFor: registry.argvExecutableNames) else {
            return nil
        }

        let afterTree = ProcessTree(afterSnapshots)
        let respawnedMatches = afterSnapshots.filter { snapshot in
            guard snapshot.id != targetIdentity,
                  !context.preExistingSameToolIDs.contains(snapshot.id) else {
                return false
            }
            return registry.match(
                snapshot,
                in: afterTree,
                disabled: context.settings.disabledRules
            )?.match.tool == tool
        }
        let respawned = !respawnedMatches.isEmpty
        let reclaimed: UInt64? = beforeMemoryBytes.map { before in
            let respawnBytes = respawnedMatches.reduce(UInt64(0)) { $0 &+ $1.physFootprint }
            return before > respawnBytes ? before - respawnBytes : 0
        }
        return CleanupHistoryMeasurement(
            reclaimedMemoryBytes: reclaimed,
            respawned: respawned,
            measuredAfterSeconds: max(0, Int(context.measureDelay / .seconds(1)))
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
        switch result {
        case .exited(let identity, let tool):
            return ClassifiedResult(identity: identity, tool: tool, outcome: .exited, skipReasonCode: nil)
        case .alreadyExited(let identity, let tool):
            return ClassifiedResult(identity: identity, tool: tool, outcome: .alreadyExited, skipReasonCode: nil)
        case .timedOut(let identity, let tool):
            return ClassifiedResult(identity: identity, tool: tool, outcome: .timedOut, skipReasonCode: nil)
        case .skipped(let identity, let tool, let reason):
            let code = skipCode(for: reason)
            return ClassifiedResult(identity: identity, tool: tool, outcome: .skipped, skipReasonCode: code)
        case .failed(let identity, let tool, _):
            return ClassifiedResult(identity: identity, tool: tool, outcome: .failed, skipReasonCode: nil)
        }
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

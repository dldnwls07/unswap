import SwiftUI
import UnswapCore
import UnswapSystem

struct GuardianProcess: Identifiable, Sendable {
    let id: ProcessIdentity
    let match: ToolMatch
    let state: ProcessState
    let canCleanVersion: Bool
    let memoryBytes: UInt64

    nonisolated var cleanupTool: Bool { match.tool == .gradle || match.tool == .kotlinDaemon }

    nonisolated var ready: Bool {
        if case .safeToClean = state { return true }
        return false
    }

    var status: LocalizedStringKey {
        switch state {
        case .unknown: "Unknown"
        case .protected: "Protected"
        case .active: "In use"
        case .observing: "Observing"
        case .idle: "Idle"
        case .safeToClean: "Meets cleanup criteria"
        }
    }

    var evidence: [Evidence] {
        switch state {
        case .active(let evidence): evidence
        case .safeToClean(let candidate): candidate.evidence
        default: []
        }
    }

    var idleDuration: Duration? {
        switch state {
        case .idle(let duration, _): duration
        case .safeToClean(let candidate): candidate.idleFor
        default: nil
        }
    }
}

actor GuardianScanner {
    private var engine = Engine()
    private let source = LibprocSource()
    private let time = SystemTimeSource()

    func scan(settings: CoreSettings) async throws -> [GuardianProcess] {
        let registry = engine.registry
        let snapshots = try await source.snapshot(argvFor: registry.argvExecutableNames)
        try Task.checkCancellation()
        let states = engine.evaluate(snapshots, at: time.now(), settings: settings)
        let tree = ProcessTree(snapshots)
        let rows = snapshots.compactMap { process -> GuardianProcess? in
            guard let state = states[process.id], state != .unknown,
                  let (rule, match) = registry.match(process, in: tree, disabled: settings.disabledRules)
            else { return nil }
            return GuardianProcess(
                id: process.id, match: match, state: state,
                canCleanVersion: rule.support.allowsCleanup(version: match.version),
                memoryBytes: process.physFootprint
            )
        }
        return rows.sorted { lhs, rhs in
            if lhs.ready != rhs.ready { return lhs.ready }
            if lhs.cleanupTool != rhs.cleanupTool { return lhs.cleanupTool }
            if lhs.memoryBytes != rhs.memoryBytes { return lhs.memoryBytes > rhs.memoryBytes }
            return lhs.id.pid < rhs.id.pid
        }
    }
}

struct GuardianProcessRow: View {
    let process: GuardianProcess

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(process.match.tool.displayName).fontWeight(.semibold)
                HStack(spacing: 5) {
                    Text(process.status)
                    if !process.cleanupTool {
                        Text("·")
                        Text("Detection only")
                    }
                }
                .foregroundStyle(.secondary)
                .font(.caption)
            }
            Spacer()
            Text(guardianBytes(process.memoryBytes)).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

struct GuardianProcessList: View {
    let monitor: UnswapMonitor
    @Binding var selected: ProcessIdentity?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let rows = monitor.processes, !rows.isEmpty {
                List(rows, selection: $selected) { process in
                    GuardianProcessRow(process: process).tag(process.id)
                }
                if let process = rows.first(where: { $0.id == selected }) {
                    Divider()
                    detail(process)
                }
            } else {
                GuardianEmptyState(failed: monitor.processScanFailed, loaded: monitor.processes != nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func detail(_ process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(process.match.tool.displayName).font(.headline)
                if let version = process.match.version { Text(verbatim: version) }
                Spacer()
                Text("PID \(process.id.pid)").foregroundStyle(.secondary)
            }
            Text(process.canCleanVersion ? "Supported for cleanup" : "Detection only")
                .foregroundStyle(.secondary)
            if process.cleanupTool {
                let isProtected = monitor.settings.protectedTools.contains(process.match.tool)
                Button(isProtected ? "Remove tool protection" : "Protect this tool") {
                    monitor.setProtection(!isProtected, for: process.match.tool)
                }
            }
            if let idle = process.idleDuration {
                let minutes = max(0, Int(idle / .seconds(60)))
                Text("Idle for \(minutes) min")
            }
            ForEach(process.evidence, id: \.code) { evidence in
                Label(evidence.displayName, systemImage: evidence.pointsToIdle ? "checkmark" : "waveform.path")
                    .font(.caption)
            }
        }
        .padding(14)
    }
}

struct GuardianEmptyState: View {
    let failed: Bool
    let loaded: Bool

    var body: some View {
        if failed {
            Label("Process information is unavailable", systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        } else if loaded {
            Text("No supported development processes found").foregroundStyle(.secondary)
        } else {
            ProgressView("Scanning development processes…").controlSize(.small)
        }
    }
}

extension ToolID {
    var displayName: LocalizedStringKey {
        switch self {
        case .gradle: "Gradle"
        case .kotlinDaemon: "Kotlin"
        case .node: "Node.js"
        case .python: "Python"
        case .mcp: "MCP"
        default: LocalizedStringKey(rawValue)
        }
    }
}

private extension Evidence {
    var displayName: LocalizedStringKey {
        switch code {
        case .clientConnections: pointsToIdle ? "No connected clients" : "Client connections"
        case .workerChildren: pointsToIdle ? "No active build workers" : "Build workers"
        case .cpuRate: pointsToIdle ? "CPU activity below threshold" : "CPU activity"
        case .diskIORate: pointsToIdle ? "Disk activity below threshold" : "Disk activity"
        case .listeningServer: value == 0 ? "No listening ports" : "Listening on a port"
        case .orphaned: "Parent process exited"
        case .relatedToolActive: pointsToIdle ? "No related build tool activity" : "Related build tool is active"
        }
    }
}

private func guardianBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
}

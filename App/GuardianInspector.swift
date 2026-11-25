import SwiftUI
import UnswapCore

struct GuardianInspectorPane: View {
    let monitor: UnswapMonitor
    let process: GuardianProcess?
    @Binding var armedIdentity: ProcessIdentity?

    var body: some View {
        if let process {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(for: process)
                    Divider()
                    metadataSection(for: process)
                    Divider()
                    evidenceSection(for: process)
                    if process.cleanupTool {
                        Divider()
                        actionSection(for: process)
                    }
                }
                .padding(16)
            }
        } else {
            ContentUnavailableView(
                "No Process Selected",
                systemImage: "list.bullet.rectangle",
                description: Text("Select a process to inspect what it is doing.")
            )
        }
    }

    private func header(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: process.toolSystemImage)
                    .foregroundStyle(.secondary)
                Text(verbatim: process.primaryTitle)
                    .font(.headline)
                    .lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(process.status)
                Text("·")
                Text("PID \(Int(process.id.pid))")
                Text("·")
                Text(guardianBytes(process.memoryBytes)).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func metadataSection(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Tool") {
                HStack(spacing: 4) {
                    Text(process.match.tool.displayName)
                    if let version = process.match.version {
                        Text(verbatim: version).foregroundStyle(.secondary)
                    }
                }
            }
            if let parent = process.descriptor.parentName {
                LabeledContent("Launched by", value: parent)
            }
            if let cwd = process.redactedWorkingDirectory {
                LabeledContent("Working folder") {
                    Text(verbatim: cwd)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
            }
            if !process.listeningPorts.isEmpty {
                let portText = process.listeningPorts.map { ":\($0)" }.joined(separator: ", ")
                LabeledContent("Ports", value: portText)
            }
            if let command = process.descriptor.commandSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Command").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: command)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.subheadline)
    }

    private func evidenceSection(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(process.canCleanVersion ? "Supported for cleanup" : "Detection only")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let idle = process.idleDuration {
                let minutes = max(0, Int(idle / .seconds(60)))
                Text("Idle for \(minutes) min")
                    .font(.caption)
            }
            ForEach(process.evidence, id: \.code) { evidence in
                Label(evidence.displayName, systemImage: evidence.pointsToIdle ? "checkmark" : "waveform.path")
                    .font(.caption)
            }
        }
    }

    private func actionSection(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let isProtected = monitor.settings.protectedTools.contains(process.match.tool)
            Button(isProtected ? "Remove tool protection" : "Protect this tool") {
                monitor.setProtection(!isProtected, for: process.match.tool)
            }
            if process.canCleanManually {
                if armedIdentity == process.id {
                    HStack(spacing: 8) {
                        Button("Confirm stop (SIGTERM)", role: .destructive) {
                            armedIdentity = nil
                            Task { await monitor.clean(identity: process.id) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(monitor.isCleaning)

                        Button("Cancel") { armedIdentity = nil }
                    }
                } else {
                    Button("Clean process") {
                        armedIdentity = process.id
                    }
                    .disabled(monitor.isCleaning)
                }
            }
        }
    }
}

struct BatchCleanupSummary: Equatable {
    let stopped: Int
    let skipped: Int
    let timedOut: Int
    let failed: Int

    init(results: [CleanupResult]) {
        var stoppedCount = 0
        var skippedCount = 0
        var timedOutCount = 0
        var failedCount = 0
        for result in results {
            switch result {
            case .exited, .alreadyExited: stoppedCount += 1
            case .skipped: skippedCount += 1
            case .timedOut: timedOutCount += 1
            case .failed: failedCount += 1
            }
        }
        self.stopped = stoppedCount
        self.skipped = skippedCount
        self.timedOut = timedOutCount
        self.failed = failedCount
    }

    var summaryText: LocalizedStringKey {
        let issues = timedOut + failed
        if issues > 0 {
            return "Stopped \(stopped), \(issues) failed or timed out."
        }
        if skipped > 0 {
            return "Stopped \(stopped), skipped \(skipped)."
        }
        return "Stopped \(stopped) processes."
    }
}

struct GuardianCleanupBanner: View {
    let singleResult: CleanupResult?
    let batchSummary: BatchCleanupSummary?
    var compact = false
    let onDismiss: () -> Void

    var body: some View {
        if let message = displayMessage {
            HStack(spacing: 8) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, compact ? 0 : 14)
            .padding(.vertical, compact ? 2 : 8)
        }
    }

    private var displayMessage: LocalizedStringKey? {
        if let batchSummary { return batchSummary.summaryText }
        return singleResult?.summaryText
    }
}

struct GuardianProcessRow: View {
    let process: GuardianProcess
    var compact = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: process.toolSystemImage)
                .foregroundStyle(iconStyle)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                subtitleLine
            }
            Spacer(minLength: 8)
            Text(guardianBytes(process.memoryBytes))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var iconStyle: Color {
        if process.ready { return .green }
        if process.isActive { return .orange }
        return .secondary
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(verbatim: compact ? process.shortMenuTitle : process.primaryTitle)
                .fontWeight(.semibold)
                .lineLimit(1)
            if !compact, let port = process.listeningPorts.first {
                Text(verbatim: ":\(port)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var subtitleLine: some View {
        HStack(spacing: 4) {
            Text(process.match.tool.displayName)
            if let parent = process.descriptor.parentName {
                Text("·")
                Text(verbatim: parent)
            }
            if !compact, let project = process.distinctProjectName {
                Text("·")
                Text(verbatim: project)
            }
            Text("·")
            Text(process.status)
        }
        .foregroundStyle(.secondary)
        .font(.caption)
        .lineLimit(1)
    }
}

extension CleanupResult {
    var summaryText: LocalizedStringKey {
        switch self {
        case .exited(let identity, _):
            "Stopped PID \(Int(identity.pid))."
        case .alreadyExited(let identity, _):
            "PID \(Int(identity.pid)) had already exited."
        case .timedOut(let identity, _):
            "Timed out waiting for PID \(Int(identity.pid)) to stop (no force quit)."
        case .skipped(let identity, _, let reason):
            reason.summaryText(pid: identity.pid)
        case .failed(let identity, _, _):
            "Failed to stop PID \(Int(identity.pid))."
        }
    }
}

private extension SkipReason {
    func summaryText(pid: PID) -> LocalizedStringKey {
        let numericPID = Int(pid)
        switch self {
        case .systemProcess, .selfProcess:
            return "Skipped PID \(numericPID): restricted process."
        case .processExited:
            return "Skipped PID \(numericPID): process already exited."
        case .executableChanged, .identityChanged:
            return "Skipped PID \(numericPID): process identity changed."
        case .protected:
            return "Skipped PID \(numericPID): tool or process is protected."
        case .becameActive:
            return "Skipped PID \(numericPID): activity resumed before stopping."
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
    var englishLabel: String {
        switch self {
        case .gradle: "Gradle"
        case .kotlinDaemon: "Kotlin"
        case .node: "Node.js"
        case .python: "Python"
        case .mcp: "MCP"
        default: rawValue
        }
    }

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

func guardianBytes(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
}

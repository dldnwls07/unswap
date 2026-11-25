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
                        .disabled(monitor.cleaningIdentity != nil)

                        Button("Cancel") { armedIdentity = nil }
                    }
                } else {
                    Button("Clean process") {
                        armedIdentity = process.id
                    }
                    .disabled(monitor.cleaningIdentity != nil)
                }
            }
        }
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

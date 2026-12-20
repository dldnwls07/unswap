import AppKit
import SwiftUI
import UnswapCore

enum ProcessFilter: String, CaseIterable, Identifiable {
    case all, ready, cleanup, detectOnly

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .ready: "Ready to clean"
        case .cleanup: "Cleanup tools"
        case .detectOnly: "Detection only"
        }
    }

    func includes(_ process: GuardianProcess) -> Bool {
        switch self {
        case .all: true
        case .ready: process.ready
        case .cleanup: process.cleanupTool
        case .detectOnly: !process.cleanupTool
        }
    }
}

struct ProcessRowContextMenu: View {
    let monitor: UnswapMonitor
    let process: GuardianProcess

    var body: some View {
        Button("Copy PID") { copy(String(process.id.pid)) }
        if let cwd = process.workingDirectory, !cwd.isEmpty {
            Button("Copy Working Folder") { copy(cwd) }
        }
        if process.cleanupTool {
            Divider()
            let isProtected = monitor.settings.protectedTools.contains(process.match.tool)
            Button(isProtected ? "Remove tool protection" : "Protect this tool") {
                monitor.setProtection(!isProtected, for: process.match.tool)
            }
        }
    }

    private func copy(_ value: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }
}

struct GuardianInspectorPane: View {
    let monitor: UnswapMonitor
    let process: GuardianProcess?
    @Binding var armedIdentity: ProcessIdentity?
    @Namespace private var actionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let process {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(for: process)
                    ProcessGuideView(monitor: monitor, process: process)
                    Divider()
                    metadataSection(for: process)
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
                description: Text("Select a process to inspect what it is doing and whether it is safe to clean.")
            )
        }
    }

    private func header(for process: GuardianProcess) -> some View {
        Label {
            Text(verbatim: process.primaryTitle).font(.headline).lineLimit(2)
        } icon: {
            Image(systemName: process.toolSystemImage)
                .foregroundStyle(.secondary)
                .morphSymbol()
                .motionStateAnimation(value: process.toolSystemImage)
                .accessibilityHidden(true)
        }
    }

    private func metadataSection(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Category") {
                HStack(spacing: 4) {
                    Text(process.match.tool.displayName)
                    if let rawVersion = process.match.version, let version = SemanticVersion(rawVersion),
                       version.prerelease == nil {
                        Text(verbatim: version.normalized).foregroundStyle(.secondary)
                    }
                }
            }
            LabeledContent("PID") { Text(verbatim: "\(Int(process.id.pid))").monospacedDigit() }
            LabeledContent(process.childCount > 0 ? "Total memory" : "Memory") {
                Text(verbatim: guardianBytes(process.memoryBytes)).rollingNumber(value: process.memoryBytes)
            }
            if process.childCount > 0 {
                LabeledContent("Processes") {
                    Text(verbatim: "\(process.processCount)").rollingNumber(value: process.processCount)
                }
            }
            if let idle = process.idleDuration {
                let minutes = max(0, Int(idle / .seconds(60)))
                LabeledContent("Idle time") { Text("\(minutes) min").rollingNumber(value: minutes) }
            }
            if !process.listeningPorts.isEmpty {
                let portText = process.listeningPorts.map { ":\($0)" }.joined(separator: ", ")
                LabeledContent("Ports", value: portText)
            }
            if let cwd = process.redactedWorkingDirectory {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Working folder").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: cwd)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let command = process.descriptor.commandSummary {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Command summary").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: command)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.subheadline)
    }

    private func actionSection(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let isProtected = monitor.settings.protectedTools.contains(process.match.tool)
            Button(isProtected ? "Remove tool protection" : "Protect this tool") {
                monitor.setProtection(!isProtected, for: process.match.tool)
            }
            .unswapControlButtonStyle()
            .accessibilityIdentifier(UnswapAccessibilityID.processInspectorProtectToggle)
            if monitor.cleaningIdentity == process.id {
                StoppingIndicator().motionActionTransition()
            } else if process.canCleanManually {
                if armedIdentity == process.id {
                    HStack(spacing: 8) {
                        Button("Confirm clean (SIGTERM)", role: .destructive) {
                            withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) {
                                armedIdentity = nil
                            }
                            Task { await monitor.clean(identity: process.id, tool: process.match.tool) }
                        }
                        .unswapProminentButtonStyle()
                        .disabled(!monitor.canClean)
                        .accessibilityIdentifier(UnswapAccessibilityID.processInspectorConfirmStop)
                        .motionMatchedGeometry(id: "cleanAction", in: actionNamespace, reduceMotion: reduceMotion)

                        Button("Cancel") {
                            withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) {
                                armedIdentity = nil
                            }
                        }
                        .unswapControlButtonStyle()
                        .accessibilityIdentifier(UnswapAccessibilityID.processInspectorCancelStop)
                        .motionActionTransition()
                    }
                } else {
                    Button("Clean") {
                        withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) {
                            armedIdentity = process.id
                        }
                    }
                    .unswapControlButtonStyle()
                    .disabled(!monitor.canClean)
                    .accessibilityIdentifier(UnswapAccessibilityID.processInspectorClean)
                    .motionMatchedGeometry(id: "cleanAction", in: actionNamespace, reduceMotion: reduceMotion)
                }
            }
        }
        .animation(UnswapMotion.snappySpring(reduceMotion: reduceMotion), value: armedIdentity == process.id)
        .motionStateAnimation(value: monitor.cleaningIdentity == process.id)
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
            let row = HStack(spacing: 8) {
                Text(message).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Dismiss", action: onDismiss).buttonStyle(PressScaleButtonStyle()).font(.caption)
            }
            if compact {
                row.padding(.horizontal, 10).padding(.vertical, 6).calmSurface(tone: .neutral)
            } else {
                row.padding(.horizontal, 14).padding(.vertical, 8)
            }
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
                .motionStateAnimation(value: iconStyle)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                titleLine
                subtitleLine
            }
            Spacer(minLength: 8)
            Text(guardianBytes(process.memoryBytes))
                .foregroundStyle(.secondary)
                .rollingNumber(value: process.memoryBytes)
        }
        .accessibilityElement(children: .combine)
    }

    private var iconStyle: Color {
        if process.isProtected { return UnswapTone.protected.color }
        if process.ready { return UnswapTone.safe.color }
        if process.isActive { return UnswapTone.critical.color }
        return UnswapTone.neutral.color
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(verbatim: compact ? process.shortMenuTitle : process.primaryTitle)
                .fontWeight(.semibold)
                .lineLimit(1)
            if !compact {
                Text(verbatim: "PID \(process.id.pid)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .fixedSize(horizontal: true, vertical: false)
            }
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
                Text("·").accessibilityHidden(true)
                Text(verbatim: parent)
            }
            if !compact, let project = process.distinctProjectName {
                Text("·").accessibilityHidden(true)
                Text(verbatim: project)
            }
            if process.childCount > 0 {
                Text("·").accessibilityHidden(true)
                Text("\(process.processCount) processes")
            }
            Text("·").accessibilityHidden(true)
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
            "Stopped PID \(String(identity.pid))."
        case .alreadyExited(let identity, _):
            "PID \(String(identity.pid)) had already exited."
        case .timedOut(let identity, _):
            "Timed out waiting for PID \(String(identity.pid)) to stop (no force quit)."
        case .skipped(let identity, _, let reason):
            reason.summaryText(pid: identity.pid)
        case .failed(let identity, _, _):
            "Failed to stop PID \(String(identity.pid))."
        }
    }
}

private extension SkipReason {
    func summaryText(pid: PID) -> LocalizedStringKey {
        let pidText = String(pid)
        switch self {
        case .systemProcess, .selfProcess:
            return "Skipped PID \(pidText): restricted process."
        case .processExited:
            return "Skipped PID \(pidText): process already exited."
        case .executableChanged, .identityChanged:
            return "Skipped PID \(pidText): process identity changed."
        case .protected:
            return "Skipped PID \(pidText): tool or process is protected."
        case .becameActive:
            return "Skipped PID \(pidText): activity resumed before stopping."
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

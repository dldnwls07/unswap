import AppKit
import SwiftUI
import UnswapCore

nonisolated private func existingDirectoryURL(atPath path: String?) -> URL? {
    guard let path, !path.isEmpty else { return nil }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
        return nil
    }
    return URL(fileURLWithPath: path, isDirectory: true)
}

struct ProcessRowContextMenu: View {
    let monitor: UnswapMonitor
    let process: GuardianProcess

    var body: some View {
        Button("Copy PID") { copy(String(process.id.pid)) }
        if let command = process.descriptor.commandSummary, !command.isEmpty {
            Button("Copy Command Summary") { copy(command) }
        }
        if let cwd = process.workingDirectory, !cwd.isEmpty {
            Button("Reveal Working Folder in Finder") {
                if let folderURL = existingDirectoryURL(atPath: cwd) {
                    NSWorkspace.shared.activateFileViewerSelecting([folderURL])
                }
            }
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
    @State private var revealedFolderURL: URL?
    @Namespace private var actionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let process {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header(for: process)
                        ProcessGuideView(monitor: monitor, process: process)
                        Divider()
                        metadataSection(for: process)
                    }
                    .padding(16)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if process.cleanupTool {
                        VStack(alignment: .leading, spacing: 0) {
                            Divider()
                            actionSection(for: process)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                        }
                        .background(.bar)
                    }
                }
            } else {
                ContentUnavailableView(
                    "No Process Selected",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Select a process to inspect what it is doing and whether it is safe to clean.")
                )
            }
        }
        .task(id: process?.workingDirectory) {
            revealedFolderURL = nil
            let path = process?.workingDirectory
            let resolved = await Task.detached(priority: .utility) { existingDirectoryURL(atPath: path) }.value
            if !Task.isCancelled { revealedFolderURL = resolved }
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
                Text(verbatim: guardianBytes(process.memoryBytes)).monospacedDigit()
            }
            if process.childCount > 0 {
                LabeledContent("Processes") {
                    Text(verbatim: "\(process.processCount)").monospacedDigit()
                }
            }
            if let idle = process.idleDuration {
                let minutes = max(0, Int(idle / .seconds(60)))
                LabeledContent("Idle time") { Text("\(minutes) min").monospacedDigit() }
            }
            if !process.listeningPorts.isEmpty {
                let portText = process.listeningPorts.map { ":\($0)" }.joined(separator: ", ")
                LabeledContent("Ports") {
                    Text(verbatim: portText)
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
            }
            metadataPathsSection(for: process)
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func metadataPathsSection(for process: GuardianProcess) -> some View {
        if let cwd = process.redactedWorkingDirectory {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text("Working folder").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let folderURL = revealedFolderURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([folderURL])
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                                .labelStyle(.iconOnly)
                                .font(.caption)
                        }
                        .buttonStyle(IconControlButtonStyle())
                        .help("Reveal Working Folder in Finder")
                        .accessibilityIdentifier(UnswapAccessibilityID.processInspectorRevealFolder)
                    }
                }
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

    private func actionSection(for process: GuardianProcess) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            let isProtected = monitor.settings.protectedTools.contains(process.match.tool)
            Button(isProtected ? "Remove tool protection" : "Protect this tool") {
                monitor.setProtection(!isProtected, for: process.match.tool)
            }
            .unswapControlButtonStyle()
            .accessibilityIdentifier(UnswapAccessibilityID.processInspectorProtectToggle)
            cleanActionControls(for: process)
        }
        .animation(UnswapMotion.snappySpring(reduceMotion: reduceMotion), value: armedIdentity == process.id)
        .motionStateAnimation(value: monitor.cleaningIdentity == process.id)
        .motionStateAnimation(value: monitor.rowsPredateSettings)
    }

    @ViewBuilder
    private func cleanActionControls(for process: GuardianProcess) -> some View {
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
                    .keyboardShortcut(.cancelAction)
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
            if monitor.rowsPredateSettings {
                Text("Updating verdict…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .motionActionTransition()
            }
        }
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
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var iconStyle: Color {
        process.statusTone.color
    }

    private var titleLine: some View {
        HStack(spacing: 6) {
            Text(verbatim: compact ? process.shortMenuTitle : process.primaryTitle)
                .fontWeight(.semibold)
                .lineLimit(1)
                .layoutPriority(1)
            if !compact {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: "PID \(process.id.pid)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            if !compact, let port = process.listeningPorts.first {
                Text(verbatim: ":\(port)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var subtitleLine: some View {
        ViewThatFits(in: .horizontal) {
            // Drop whole parts (launcher, project, count) instead of clipping each to "…".
            ForEach([3, 2, 1, 0], id: \.self) { subtitleLine(detail: $0) }
        }
        .foregroundStyle(.secondary)
        .font(.caption)
    }

    private func subtitleLine(detail: Int) -> some View {
        HStack(spacing: 4) {
            Text(process.match.tool.displayName)
            if detail >= 3, let parent = process.descriptor.parentName {
                Text(verbatim: "·").accessibilityHidden(true)
                Text(verbatim: parent)
            }
            if detail >= 2, !compact, let project = process.distinctProjectName {
                Text(verbatim: "·").accessibilityHidden(true)
                Text(verbatim: project)
            }
            if detail >= 1, process.childCount > 0 {
                Text(verbatim: "·").accessibilityHidden(true)
                Text("\(process.processCount) processes")
            }
            Text(verbatim: "·").accessibilityHidden(true)
            Text(process.status)
        }
        .lineLimit(1)
    }
}

extension CleanupResult {
    var tone: UnswapTone {
        switch self {
        case .exited, .alreadyExited: .safe
        case .skipped, .timedOut: .caution
        case .failed: .critical
        }
    }

    var symbolName: String {
        switch tone {
        case .safe: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "xmark.circle.fill"
        default: "info.circle"
        }
    }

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

extension SkipReason {
    static func historyDescription(forCode code: String) -> LocalizedStringKey? {
        switch code {
        case "observationStale":
            "Sleep or missed scans occurred; activity must be observed again"
        case "becameActive":
            "Activity resumed before stopping"
        case "protected":
            "Tool or process is protected"
        case "identityChanged", "executableChanged":
            "Process identity changed"
        case "processExited":
            "Process already exited"
        case "systemProcess", "selfProcess":
            "Restricted process"
        default:
            nil
        }
    }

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
        case .observationStale:
            return "Skipped PID \(pidText): sleep or missed scans occurred, so activity must be observed again."
        }
    }
}

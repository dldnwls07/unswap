import AppKit
import Foundation
import SwiftUI
import UnswapCore

struct PausedScanBanner: View {
    var resumeAccessibilityID: String?
    let onResume: () -> Void

    var body: some View {
        HStack {
            Label("Scanning paused", systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if let resumeAccessibilityID {
                Button("Resume", action: onResume)
                    .buttonStyle(.link)
                    .font(.caption)
                    .accessibilityIdentifier(resumeAccessibilityID)
            } else {
                Button("Resume", action: onResume)
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }
}

struct ScanDelayedBanner: View {
    var compact = false

    var body: some View {
        Label("Scan delayed", systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(UnswapTone.caution.color)
            .padding(.horizontal, compact ? 0 : 14)
            .padding(.vertical, compact ? 0 : 6)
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

struct ProcessGuideView: View {
    let monitor: UnswapMonitor
    let process: GuardianProcess

    var body: some View {
        verdictCallout()
        Divider()
        explanationSection()
        // Detect-only rows carry no idle evidence; the callout above already says why.
        if process.cleanupTool || !process.evidence.isEmpty {
            Divider()
            evidenceSection()
        }
    }

    private func verdictCallout() -> some View {
        let judgment = process.judgment
        let verdict = judgment.verdict
        let staleTitle: LocalizedStringKey? =
            monitor.isPaused ? "Scanning paused"
            : monitor.scanDelayed ? "Scan delayed"
            : monitor.rowsPredateSettings ? "Updating verdict…"
            : nil
        let tone = staleTitle == nil ? verdict.tone : .caution
        return VerdictCallout(tone: tone, accessibilityID: UnswapAccessibilityID.processInspectorVerdict) {
            Label(
                staleTitle ?? verdict.headline(thresholdMinutes: judgment.thresholdMinutes),
                systemImage: staleTitle == nil ? verdict.symbolName : "clock"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tone.color)
            .morphSymbol()
            Text(
                staleTitle == nil
                    ? verdict.description(canCleanManually: process.canCleanManually)
                    : "The evidence below is from the last scan."
            )
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .motionStateAnimation(value: judgment)
        .motionStateAnimation(value: staleTitle != nil)
    }

    private func explanationSection() -> some View {
        let guide = process.guide
        let stopTint = process.cleanupTool ? Color.secondary : UnswapTone.caution.color
        let stopSymbol = process.cleanupTool ? "arrow.clockwise" : "exclamationmark.circle"
        return VStack(alignment: .leading, spacing: 10) {
            InspectorItem(
                title: "What is this", body: Text(guide.whatIsIt),
                symbol: "doc.text", tint: .secondary
            )
            InspectorItem(
                title: "What happens if stopped", body: Text(guide.afterStopping),
                symbol: stopSymbol, tint: stopTint
            )
            InspectorItem(
                title: "Who launched it", body: ProcessGuideCatalog.launchContext(for: process),
                symbol: "arrow.turn.down.right", tint: .secondary
            )
        }
    }

    private func evidenceSection() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Judgment evidence")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if process.evidence.isEmpty {
                Text("Detailed activity signals are unavailable for this assessment.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(process.evidence, id: \.code) { evidence in
                    Label(evidence.displayName, systemImage: evidence.pointsToIdle ? "checkmark" : "xmark")
                        .font(.caption)
                        .foregroundStyle(evidence.pointsToIdle ? Color.primary : UnswapTone.caution.color)
                        .morphSymbol()
                        .motionStateAnimation(value: evidence.pointsToIdle)
                        .accessibilityValue(Text(evidence.pointsToIdle ? "Consistent with idle" : "Indicates activity"))
                }
            }
        }
    }
}

extension ProcessJudgment.Verdict {
    var rowStatus: LocalizedStringKey {
        switch self {
        case .safeToClean: "Ready to clean"
        case .idleBelowThreshold, .idleWakeHold: "Idle"
        case .observing: "Observing"
        case .active: "In use"
        case .detectOnlyActive, .detectOnlyIdle, .unsupportedVersion: "Detection only"
        case .protected: "Protected"
        }
    }

    func headline(thresholdMinutes: Int?) -> LocalizedStringKey {
        switch self {
        case .safeToClean:
            "Ready to clean"
        case .idleBelowThreshold:
            if let thresholdMinutes {
                "Idle, below the cleanup threshold of \(thresholdMinutes) min."
            } else {
                "Idle, below the cleanup threshold."
            }
        case .idleWakeHold:
            "Idle. Cleanup is temporarily on hold."
        case .observing:
            "Still observing activity"
        case .active:
            "In use right now"
        case .detectOnlyActive, .detectOnlyIdle, .unsupportedVersion:
            "Detection only"
        case .protected:
            "Protected"
        }
    }

    var symbolName: String {
        switch self {
        case .safeToClean: "checkmark.shield"
        case .idleBelowThreshold, .idleWakeHold: "clock"
        case .observing: "hourglass"
        case .active: "nosign"
        case .detectOnlyActive, .detectOnlyIdle, .unsupportedVersion: "eye"
        case .protected: "lock.shield"
        }
    }

    var tone: UnswapTone {
        switch self {
        case .safeToClean: .safe
        case .idleBelowThreshold, .idleWakeHold, .observing,
             .detectOnlyActive, .detectOnlyIdle, .unsupportedVersion: .caution
        case .active: .critical
        case .protected: .protected
        }
    }

    func description(canCleanManually: Bool) -> LocalizedStringKey {
        switch self {
        case .safeToClean:
            "Unswap checks for activity again before sending SIGTERM."
        case .idleBelowThreshold, .idleWakeHold:
            if canCleanManually {
                "You can clean it manually from this panel."
            } else {
                "Unswap is waiting for another assessment before allowing cleanup."
            }
        case .observing:
            "Unswap is collecting activity samples for this process."
        case .active:
            "Stopping it now could interrupt running work."
        case .detectOnlyActive:
            "Currently active and shown for memory visibility only. Stop it from the app that started it."
        case .detectOnlyIdle:
            if canCleanManually {
                "Its launching app exited and nothing connects to it. You can clean it manually from this panel."
            } else {
                "Shown for memory visibility only. Close it from the app or terminal that started it if needed."
            }
        case .unsupportedVersion:
            "This version is outside Unswap's verified cleanup range, so it is shown for visibility only."
        case .protected:
            "Protection blocks cleanup for this process."
        }
    }
}

private struct ProcessGuide: Sendable {
    let whatIsIt: LocalizedStringResource
    let afterStopping: LocalizedStringResource
}

private enum ProcessGuideCatalog {
    static func guide(for tool: ToolID) -> ProcessGuide {
        guidesByID[tool.rawValue] ?? ProcessGuide(
            whatIsIt: "A background developer tool process detected on this Mac.",
            afterStopping: "Stopping an unfamiliar process may interrupt the app that launched it."
        )
    }

    static func launchContext(for process: GuardianProcess) -> Text {
        if let leftBehind = process.leftBehind {
            return leftBehind.context(workingFolder: process.redactedWorkingDirectory)
        }
        let parent = process.descriptor.parentName
        let cwd = process.redactedWorkingDirectory
        let orphaned = process.evidence.contains { $0.code == .orphaned }
        switch (parent, cwd) {
        case let (parent?, cwd?):
            return Text("Launched by \(parent) in \(cwd).")
        case (let parent?, nil):
            return Text("Launched by \(parent). Working folder is unavailable.")
        case (nil, let cwd?):
            return orphaned
                ? Text("Its launching app exited (working folder: \(cwd)).")
                : Text("Launching app is unknown (working folder: \(cwd)).")
        case (nil, nil):
            return orphaned
                ? Text("Its launching app has already exited, and no working folder was reported.")
                : Text("Neither the launching app nor a working folder was reported by macOS.")
        }
    }

    private static let guidesByID: [String: ProcessGuide] = [
        ToolID.gradle.rawValue: ProcessGuide(
            whatIsIt: "A background JVM process that Gradle keeps running to make repeated builds faster.",
            afterStopping: "The next Gradle build can take longer while a new daemon starts."
        ),
        ToolID.kotlinDaemon.rawValue: ProcessGuide(
            whatIsIt: "A background Kotlin compiler daemon shared across builds to avoid warming up a fresh JVM.",
            afterStopping: "The next Kotlin compile can take longer while a new daemon starts."
        ),
        ToolID.mcp.rawValue: ProcessGuide(
            whatIsIt: "A Model Context Protocol (MCP) tool server launched by an AI app to connect external tools.",
            afterStopping: "Stopping the server can disconnect its tools in the AI app that launched it."
        ),
        ToolID.node.rawValue: ProcessGuide(
            whatIsIt: "A Node.js runtime running a local dev server, bundler, language server, or script.",
            afterStopping: "Stopping it ends the running server or script."
        ),
        ToolID.python.rawValue: ProcessGuide(
            whatIsIt: "A Python interpreter running a dev server, notebook kernel, language server, or script.",
            afterStopping: "Stopping it ends the running process and discards unsaved in-memory data."
        )
    ]
}

private extension GuardianProcess {
    var guide: ProcessGuide { ProcessGuideCatalog.guide(for: match.tool) }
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
        case .launchedProcesses: "A process it launched is busy"
        }
    }
}

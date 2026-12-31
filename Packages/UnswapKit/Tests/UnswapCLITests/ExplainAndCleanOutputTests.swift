import Foundation
import Testing
@testable import unswap_cli

@Suite struct ExplainAndCleanOutputTests {
    @Test func explainHelpersFormatStateVersionAndEvidenceLines() {
        #expect(formatIdleStateExplanation(durationText: "2 min", isCandidate: true)
            == "Idle for 2 min. The idle threshold or wake hold still applies.")
        #expect(formatIdleStateExplanation(durationText: "5 min", isCandidate: false)
            == "Idle for 5 min. Its rule or version does not support cleanup.")

        #expect(formatVersionSupport(version: nil, supportedMajors: nil, allowsCleanup: false)
            == "Unknown (detect-only rule)")
        #expect(formatVersionSupport(version: "8.10", supportedMajors: [9, 8], allowsCleanup: true)
            == "8.10 (supported for cleanup)")
        #expect(formatVersionSupport(version: "7.6", supportedMajors: [9, 8], allowsCleanup: false)
            == "7.6 (cleanup supports major versions 8, 9)")

        #expect(formatEvidenceLine(detail: "Average CPU: 0.2% of one core", pointsToIdle: true)
            == "Average CPU: 0.2% of one core [quiet]")
        #expect(formatEvidenceLine(detail: "Inbound TCP connections: 2", pointsToIdle: false)
            == "Inbound TCP connections: 2 [activity]")
    }

    @Test func explainLinesRenderUnknownAndMatchedReports() {
        let unknown = formatExplainLines(ExplainReport(
            pid: 99,
            executableName: "zsh",
            ruleLine: nil,
            detail: nil,
            versionLine: nil,
            evidenceLines: [],
            stateExplanation: "Unknown. No rule matched this process."
        ))
        #expect(unknown == [
            "PID 99 (zsh)",
            "Rule match: None",
            "State: Unknown. No rule matched this process."
        ])

        let matched = formatExplainLines(ExplainReport(
            pid: 1234,
            executableName: "java",
            ruleLine: "gradle (daemon)",
            detail: "GradleDaemon",
            versionLine: "9.1.0 (supported for cleanup)",
            evidenceLines: ["Inbound TCP connections: 0 [quiet]"],
            stateExplanation: "Active. At least one signal indicates activity."
        ))
        #expect(matched == [
            "PID 1234 (java)",
            "Rule match: gradle (daemon)",
            "Detail: GradleDaemon",
            "Version: 9.1.0 (supported for cleanup)",
            "- Inbound TCP connections: 0 [quiet]",
            "State: Active. At least one signal indicates activity."
        ])
    }

    @Test func processSummaryOmitsMissingVersion() {
        let memText = ByteCountFormatter.string(fromByteCount: 1_048_576, countStyle: .memory)
        #expect(formatProcessSummary(
            pid: 100, toolName: "gradle", version: "8.11", memoryBytes: 1_048_576, stateCode: "idle"
        ) == "PID 100 · gradle 8.11 · \(memText) · idle")
        #expect(formatProcessSummary(
            pid: 101, toolName: "mcp", version: nil, memoryBytes: 1_048_576, stateCode: "observing"
        ) == "PID 101 · mcp · \(memText) · observing")
    }

    @Test func cleanStepFailureFormatsEveryInterruption() {
        #expect(formatStepFailure(.exited, pid: 42) == "PID 42 exited before cleanup could run.")
        #expect(formatStepFailure(.protected, pid: 42) == "PID 42 became protected. Stopping.")
        #expect(formatStepFailure(.active, pid: 42) == "PID 42 resumed activity during observation. Stopping.")
        #expect(formatStepFailure(.unknown, pid: 42) == "PID 42 is no longer recognized. Stopping.")
    }

    @Test func cleanOutcomeReportsSuccessAndFailureExitCodes() {
        let reclaimedText = ByteCountFormatter.string(fromByteCount: 2_097_152, countStyle: .memory)
        #expect(formatSuccessOutcome(
            pid: 500, toolName: "gradle", alreadyExited: false, reclaimedMemoryBytes: 2_097_152, respawned: true
        ) == CleanOutcomeReport(
            stdoutLines: [
                "Stopped PID 500 (gradle) via SIGTERM.",
                "Reclaimed memory (10s check): \(reclaimedText)",
                "Warning: a new gradle process spawned within 10s."
            ],
            stderrLine: nil,
            exitCode: 0
        ))
        #expect(formatSuccessOutcome(
            pid: 501, toolName: "kotlin", alreadyExited: true, reclaimedMemoryBytes: nil, respawned: false
        ) == CleanOutcomeReport(
            stdoutLines: ["PID 501 (kotlin) had already exited."],
            stderrLine: nil,
            exitCode: 0
        ))
        #expect(formatFailureOutcome(pid: 502, detail: "", kind: .timedOut) == CleanOutcomeReport(
            stdoutLines: [],
            stderrLine: "Timed out waiting for PID 502 to exit (no SIGKILL sent).",
            exitCode: 1
        ))
        #expect(formatFailureOutcome(pid: 503, detail: "protected", kind: .skipped) == CleanOutcomeReport(
            stdoutLines: [],
            stderrLine: "Skipped PID 503: protected",
            exitCode: 1
        ))
        #expect(formatFailureOutcome(pid: 504, detail: "EPERM", kind: .failed) == CleanOutcomeReport(
            stdoutLines: [],
            stderrLine: "Failed to clean PID 504: EPERM",
            exitCode: 1
        ))
    }

    @Test func unsupportedVersionRefusalNamesSupportedMajors() {
        #expect(formatUnsupportedVersionRefusal(pid: 4101, toolName: "gradle", version: "10.0", supportedMajors: [9, 8])
            == "PID 4101 (gradle) version 10.0 is not supported for cleanup "
            + "(supports major versions 8, 9). Refusing cleanup.")
        #expect(formatUnsupportedVersionRefusal(pid: 4150, toolName: "kotlin", version: nil, supportedMajors: [2])
            == "PID 4150 (kotlin) version unknown is not supported for cleanup "
            + "(supports major versions 2). Refusing cleanup.")
    }
}

import Foundation
import UnswapCore
import UnswapSystem

func formatIdleStateExplanation(durationText: String, isCandidate: Bool) -> String {
    if isCandidate {
        "Idle for \(durationText). The idle threshold or wake hold still applies."
    } else {
        "Idle for \(durationText). Its rule or version does not support cleanup."
    }
}

func formatVersionSupport(version: String?, supportedMajors: [Int]?, allowsCleanup: Bool) -> String {
    let name = version ?? "Unknown"
    guard let supportedMajors else {
        return "\(name) (detect-only rule)"
    }
    if allowsCleanup {
        return "\(name) (supported for cleanup)"
    }
    let majors = supportedMajors.sorted().map(String.init).joined(separator: ", ")
    return "\(name) (cleanup supports major versions \(majors))"
}

func formatEvidenceLine(detail: String, pointsToIdle: Bool) -> String {
    "\(detail) [\(pointsToIdle ? "quiet" : "activity")]"
}

struct ExplainReport: Equatable {
    let pid: PID
    let executableName: String
    let ruleLine: String?
    let detail: String?
    let versionLine: String?
    let evidenceLines: [String]
    let stateExplanation: String
}

func formatExplainLines(_ report: ExplainReport) -> [String] {
    var lines = ["PID \(report.pid) (\(report.executableName))"]
    if let ruleLine = report.ruleLine {
        lines.append("Rule match: \(ruleLine)")
        if let detail = report.detail, !detail.isEmpty {
            lines.append("Detail: \(detail)")
        }
        if let versionLine = report.versionLine {
            lines.append("Version: \(versionLine)")
        }
        for line in report.evidenceLines {
            lines.append("- \(line)")
        }
    } else {
        lines.append("Rule match: None")
    }
    lines.append("State: \(report.stateExplanation)")
    return lines
}

extension ProcessState {
    var explanation: String {
        switch self {
        case .unknown: "Unknown. No rule matched this process."
        case .protected: "Protected. Settings exempt this process or tool."
        case .active: "Active. At least one signal indicates activity."
        case .observing: "Observing. More quiet samples are needed to establish idleness."
        case .idle(let duration, let candidate):
            formatIdleStateExplanation(durationText: duration.formatted(), isCandidate: candidate)
        case .safeToClean(let candidate):
            "Safe to clean. The process has been idle for \(candidate.idleFor.formatted())."
        }
    }
}

private func versionSupport(_ diagnosis: ProcessDiagnosis) -> String {
    let version = diagnosis.match.version
    switch diagnosis.support {
    case .detectOnly:
        return formatVersionSupport(version: version, supportedMajors: nil, allowsCleanup: false)
    case .cleanup(let supportedMajors):
        return formatVersionSupport(
            version: version,
            supportedMajors: Array(supportedMajors),
            allowsCleanup: diagnosis.support.allowsCleanup(version: version)
        )
    }
}

private func describe(_ item: Evidence) -> String {
    let value = item.value?.formatted(.number.precision(.fractionLength(0...2))) ?? "Unknown"
    let detail: String
    switch item.code {
    case .clientConnections: detail = "Inbound TCP connections: \(value)"
    case .workerChildren: detail = "Worker child processes: \(value)"
    case .cpuRate: detail = "Average CPU: \(value)% of one core"
    case .diskIORate: detail = "Disk I/O: \(value) bytes per minute"
    case .listeningServer: detail = "TCP listening ports: \(value)"
    case .orphaned: detail = "The process has been reparented to launchd"
    case .relatedToolActive: detail = item.pointsToIdle ? "No Gradle activity detected" : "Gradle shows activity"
    case .launchedProcesses: detail = "A process it launched is busy or cannot be checked"
    }
    return formatEvidenceLine(detail: detail, pointsToIdle: item.pointsToIdle)
}

func explain(_ process: ProcessSnapshot, diagnosis: ProcessDiagnosis?) {
    let ruleLine = diagnosis.map { diagnosis in
        let role = diagnosis.match.role.map { " (\($0.rawValue))" } ?? ""
        return "\(diagnosis.match.tool.rawValue)\(role)"
    }
    let lines = formatExplainLines(ExplainReport(
        pid: process.id.pid,
        executableName: process.executableName,
        ruleLine: ruleLine,
        detail: diagnosis?.match.detail,
        versionLine: diagnosis.map(versionSupport),
        evidenceLines: diagnosis?.evidence.map(describe) ?? [],
        stateExplanation: (diagnosis?.state ?? .unknown).explanation
    ))
    print(lines.joined(separator: "\n"))
}

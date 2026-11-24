import Foundation
import UnswapCore

extension ProcessState {
    var code: String {
        switch self {
        case .unknown: "unknown"
        case .protected: "protected"
        case .active: "active"
        case .observing: "observing"
        case .idle: "idle"
        case .safeToClean: "safeToClean"
        }
    }

    var explanation: String {
        switch self {
        case .unknown: "Unknown. No rule matched this process."
        case .protected: "Protected. Settings exempt this process or tool."
        case .active: "Active. At least one signal indicates activity."
        case .observing: "Observing. More quiet samples are needed to establish idleness."
        case .idle(let duration, let candidate):
            if candidate {
                "Idle for \(duration.formatted()). The idle threshold or wake hold still applies."
            } else {
                "Idle for \(duration.formatted()). Its rule or version does not support cleanup."
            }
        case .safeToClean(let candidate):
            "Safe to clean. The process has been idle for \(candidate.idleFor.formatted())."
        }
    }
}

private func versionSupport(_ diagnosis: ProcessDiagnosis) -> String {
    let version = diagnosis.match.version
    let name = version ?? "Unknown"
    switch diagnosis.support {
    case .detectOnly:
        return "\(name) (detect-only rule)"
    case .cleanup(let supportedMajors):
        if diagnosis.support.allowsCleanup(version: version) {
            return "\(name) (supported for cleanup)"
        }
        let majors = supportedMajors.sorted().map(String.init).joined(separator: ", ")
        return "\(name) (cleanup supports major versions \(majors))"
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
    }
    return "\(detail) [\(item.pointsToIdle ? "quiet" : "activity")]"
}

func explain(_ process: ProcessSnapshot, diagnosis: ProcessDiagnosis?) {
    print("PID \(process.id.pid) (\(process.executableName))")
    if let diagnosis {
        let role = diagnosis.match.role.map { " (\($0.rawValue))" } ?? ""
        print("Rule match: \(diagnosis.match.tool.rawValue)\(role)")
        print("Version: \(versionSupport(diagnosis))")
        for item in diagnosis.evidence {
            print("- \(describe(item))")
        }
    } else {
        print("Rule match: None")
    }
    print("State: \((diagnosis?.state ?? .unknown).explanation)")
}

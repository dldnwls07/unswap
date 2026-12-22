import SwiftUI
import UnswapCore

// How the App words cleanup results and skip reasons.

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

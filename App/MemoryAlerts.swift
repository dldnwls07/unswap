import SwiftUI
import UnswapCore
import UserNotifications

/// Posts the calm low-memory notification that `MemoryAlertGate` asks for. It only informs: clicking
/// it opens Unswap on the evidence, and nothing is cleaned from here.
@MainActor
enum MemoryAlertNotifier {
    nonisolated static let pageKey = "page"

    /// Asks for permission when the user turns alerts on; false when macOS or the user declined.
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
    }

    static func canShowBanners() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized && settings.alertSetting == .enabled
    }

    static func post(_ reason: MemoryAlertGate.Reason, stats: MemoryStats, ready: [GuardianProcess]) {
        let content = UNMutableNotificationContent()
        content.title = switch reason {
        case .pressure: String(localized: "Memory pressure is high")
        case .swap: String(localized: "Swap is building up: \(guardianBytes(stats.swapUsedBytes))")
        }
        if ready.isEmpty {
            content.body = String(localized: "Open Unswap to see which development processes are using memory.")
        } else {
            let bytes = guardianBytes(ready.reduce(UInt64(0)) { $0 &+ $1.memoryBytes })
            let count = ready.count
            content.body = String(localized: "Idle development processes ready to clean: \(count), using \(bytes).")
        }
        // Calm: a banner without sound. Clicking shows the reason, the processes when some are ready.
        content.userInfo = [pageKey: ready.isEmpty ? "memory" : "processes"]
        let request = UNNotificationRequest(identifier: "unswap.memoryAlert", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// The page a clicked alert opens.
    nonisolated static func page(for response: UNNotificationResponse) -> AppPage {
        response.notification.request.content.userInfo[pageKey] as? String == "processes" ? .processes : .memory
    }
}

/// Settings section for the opt-in alerts; turning them on asks macOS for permission.
struct MemoryAlertsSection: View {
    let monitor: UnswapMonitor
    @State private var denied = false

    var body: some View {
        Section {
            Toggle("Notify when memory runs low", isOn: Binding(
                get: { monitor.memoryAlertsEnabled },
                set: { enabled in Task { denied = !(await monitor.setMemoryAlerts(enabled)) } }
            ))
            .accessibilityIdentifier(UnswapAccessibilityID.settingsMemoryAlertsToggle)
            .task { if await monitor.dropMemoryAlertsIfRevoked() { denied = true } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { if await monitor.dropMemoryAlertsIfRevoked() { denied = true } }
            }
        } header: {
            Text("Notifications")
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                Text("""
                Off by default. Unswap tells you when memory pressure rises or swap passes a quarter of RAM, \
                at most once an hour. A notification never cleans anything.
                """)
                if denied {
                    Text("Notifications are off for Unswap. Allow them in System Settings → Notifications.")
                        .foregroundStyle(UnswapTone.caution.color)
                }
            }
        }
    }
}

extension UnswapAppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let page = MemoryAlertNotifier.page(for: response)
        await MainActor.run {
            // A click can launch Unswap before its scenes bind `showPage`; bindDelegate opens it then.
            if let showPage { showPage(page) } else { pendingPage = page }
        }
    }

    /// A menu bar app is often frontmost while the panel is open; still show the banner then.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner]
    }
}

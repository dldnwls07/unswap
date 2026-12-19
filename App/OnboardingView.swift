import AppKit
import ServiceManagement
import SwiftUI
import UnswapCore
import UnswapSystem

enum OnboardingState {
    static let completedKey = "unswap.onboardingCompleted"
}

struct OnboardingView: View {
    private static let idleOptions = [15, 30, 60, 120, 180]

    let monitor: UnswapMonitor
    @AppStorage(OnboardingState.completedKey) private var onboardingCompleted = false
    @Environment(\.dismiss) private var dismiss
    @State private var selectedIdleMinutes: Int
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    init(monitor: UnswapMonitor) {
        self.monitor = monitor
        let current = monitor.idleMinutes
        _selectedIdleMinutes = State(initialValue: Self.idleOptions.contains(current) ? current : 60)
    }

    private var showsMenuBarHint: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerSection
            Divider()
            capabilitiesSection
            preferencesSection
            noticesSection
            Divider()
            footerSection
        }
        .padding(24)
        .frame(width: 480)
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 14) {
            Group {
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .interpolation(.high)
                } else {
                    Image(systemName: "memorychip")
                        .font(.system(size: 36))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 48, height: 48)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text("Unswap")
                    .font(.title2.weight(.semibold))
                Text("Your development environment should clean up after itself.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var capabilitiesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            capabilityRow(
                symbol: "list.bullet.rectangle",
                text: "Detects forgotten Gradle, Kotlin, Node, Python, and MCP processes quietly in the background."
            )
            capabilityRow(
                symbol: "checkmark.shield",
                text: "Checks active builds and client connections before allowing safe SIGTERM cleanup."
            )
            capabilityRow(
                symbol: "trash",
                text: "Lists regenerable developer caches and moves them to Trash so you can restore anytime."
            )
        }
    }

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Idle cleanup threshold")
                    .font(.subheadline.weight(.medium))
                Picker("Idle cleanup threshold", selection: $selectedIdleMinutes) {
                    ForEach(Self.idleOptions, id: \.self) { minutes in
                        Text(idleOptionLabel(minutes)).tag(minutes)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Toggle("Start at Mac login", isOn: Binding(
                get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                set: updateLoginItem
            ))
            if loginStatus == .requiresApproval {
                Button("Approve in System Settings") {
                    SMAppService.openSystemSettingsLoginItems()
                }
                .buttonStyle(.link)
            }
            if let loginError {
                Text(verbatim: loginError)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(.quaternary.opacity(0.4), in: UnswapTokens.Shape.card(UnswapTokens.Radius.group))
    }

    private var noticesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                "Unswap does not collect source code, API keys, or usage data. All data stays on this Mac.",
                systemImage: "lock.shield"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if showsMenuBarHint {
                Label(
                    "On macOS 26 and later, enable Unswap in System Settings → Menu Bar to keep the icon visible.",
                    systemImage: "menubar.rectangle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footerSection: some View {
        HStack {
            Spacer()
            Button("Skip") {
                onboardingCompleted = true
                dismiss()
            }
            .unswapControlButtonStyle()
            .accessibilityIdentifier(UnswapAccessibilityID.onboardingSkip)
            Button("Get Started") {
                if selectedIdleMinutes != monitor.idleMinutes {
                    monitor.updateGuardian(
                        idleMinutes: selectedIdleMinutes,
                        protectedTools: monitor.settings.protectedTools,
                        disabledRules: monitor.settings.disabledRules
                    )
                }
                onboardingCompleted = true
                dismiss()
            }
            .unswapProminentButtonStyle()
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier(UnswapAccessibilityID.onboardingGetStarted)
        }
    }
}

private extension OnboardingView {
    func capabilityRow(symbol: String, text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: 18)
                .padding(.top, 2)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    func idleOptionLabel(_ minutes: Int) -> LocalizedStringKey {
        switch minutes {
        case 15: "15m"
        case 30: "30m"
        case 60: "1h"
        case 120: "2h"
        case 180: "3h"
        default: "\(minutes) min"
        }
    }

    func updateLoginItem(_ enabled: Bool) {
        let service = SMAppService.mainApp
        loginError = nil
        defer { loginStatus = service.status }
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            loginError = error.localizedDescription
        }
    }
}

private struct FirstRunOnboardingModifier: ViewModifier {
    let monitor: UnswapMonitor
    @AppStorage(OnboardingState.completedKey) private var onboardingCompleted = false

    func body(content: Content) -> some View {
        content.sheet(
            isPresented: Binding(
                get: { !onboardingCompleted },
                set: { presented in
                    if !presented { onboardingCompleted = true }
                }
            )
        ) {
            OnboardingView(monitor: monitor)
        }
    }
}

extension View {
    func firstRunOnboardingSheet(monitor: UnswapMonitor) -> some View {
        modifier(FirstRunOnboardingModifier(monitor: monitor))
    }
}

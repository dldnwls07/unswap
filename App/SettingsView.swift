import AppKit
import ServiceManagement
import SwiftUI
import UnswapCore
import UnswapSystem

struct AppSettingsView: View {
    let monitor: UnswapMonitor
    @AppStorage(BackgroundMode.storageKey) private var backgroundModeRaw = BackgroundMode.alwaysKeepRunning.rawValue
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    private var backgroundModeBinding: Binding<BackgroundMode> {
        Binding(
            get: { BackgroundMode(rawValue: backgroundModeRaw) ?? .alwaysKeepRunning },
            set: { backgroundModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Start at Mac login", isOn: Binding(
                    get: { status == .enabled || status == .requiresApproval },
                    set: update
                ))
                if status == .requiresApproval {
                    Button("Approve in System Settings") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error {
                    Text(verbatim: error).foregroundStyle(.secondary)
                }
            }
            Section("Background") {
                BackgroundModePicker(selection: backgroundModeBinding)
            }
            Section("Cleanup criteria") {
                Stepper(value: Binding(
                    get: { monitor.idleMinutes },
                    set: {
                        monitor.updateGuardian(idleMinutes: $0, protectedTools: monitor.settings.protectedTools,
                                               disabledRules: monitor.settings.disabledRules)
                    }
                ), in: 15...180, step: 5) {
                    Text("Idle threshold: \(monitor.idleMinutes) min")
                }
                Text("A quiet supported process can meet cleanup criteria after this time.")
                    .foregroundStyle(.secondary)
            }
            Section("Protected tools") {
                Toggle("Protect Gradle", isOn: protection(for: .gradle))
                Toggle("Protect Kotlin", isOn: protection(for: .kotlinDaemon))
            }
            Section("Detection only") {
                ForEach([ToolID.node, .python, .mcp], id: \.self) { tool in
                    Toggle(tool.displayName, isOn: detection(for: tool))
                }
            }
            Section("Updates") {
                LabeledContent(
                    "Current version",
                    value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
                )
                HStack {
                    Button("Check for Updates") {
                        Task { await monitor.checkForUpdates() }
                    }
                    .disabled(monitor.checkingUpdates)
                    if monitor.checkingUpdates {
                        ProgressView().controlSize(.small)
                    }
                }
                updateStatusView
            }
        }
        .formStyle(.grouped)
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private func protection(for tool: ToolID) -> Binding<Bool> {
        Binding {
            monitor.settings.protectedTools.contains(tool)
        } set: { enabled in
            monitor.setProtection(enabled, for: tool)
        }
    }

    private func detection(for tool: ToolID) -> Binding<Bool> {
        Binding {
            !monitor.settings.disabledRules.contains(tool)
        } set: { enabled in
            var disabled = monitor.settings.disabledRules
            if enabled { disabled.remove(tool) } else { disabled.insert(tool) }
            monitor.updateGuardian(idleMinutes: monitor.idleMinutes, protectedTools: monitor.settings.protectedTools,
                                   disabledRules: disabled)
        }
    }

    private func update(_ enabled: Bool) {
        let service = SMAppService.mainApp
        error = nil
        defer { status = service.status }
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch monitor.updateState {
        case .idle:
            EmptyView()
        case .upToDate:
            Text("Unswap is up to date.")
                .foregroundStyle(.secondary)
        case .rateLimited:
            Text("GitHub rate limit reached. Try again later.")
                .foregroundStyle(.secondary)
        case .failed(let message):
            Text(verbatim: message)
                .foregroundStyle(.secondary)
        case .available(let offer, _):
            VStack(alignment: .leading, spacing: 6) {
                Text("Version \(offer.version) is available.")
                    .fontWeight(.semibold)
                Text("Ad-hoc builds update manually. Verify the SHA-256 checksum after downloading.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let notes = offer.notes {
                    Text(verbatim: String(notes.prefix(300)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Button("Open Release Page") {
                        NSWorkspace.shared.open(offer.releaseURL)
                    }
                    if let downloadURL = offer.downloadURL {
                        Button("Download") {
                            NSWorkspace.shared.open(downloadURL)
                        }
                    }
                    Button("Skip This Version") {
                        monitor.skipUpdate(version: offer.version)
                    }
                }
            }
        }
    }
}

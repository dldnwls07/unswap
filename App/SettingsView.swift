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
    @State private var idleMinutesDraft: Int
    @FocusState private var idleFieldFocused: Bool
    private var launchAtLogin: Bool { status == .enabled || status == .requiresApproval }

    init(monitor: UnswapMonitor) {
        self.monitor = monitor
        _idleMinutesDraft = State(initialValue: monitor.idleMinutes)
    }

    private var backgroundModeBinding: Binding<BackgroundMode> {
        Binding(
            get: { BackgroundMode(rawValue: backgroundModeRaw) ?? .alwaysKeepRunning },
            set: { backgroundModeRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            updateHeader
            Section("General") {
                Picker("Automatically check for updates", selection: Binding(
                    get: { monitor.updates.cadence },
                    set: { monitor.updates.setCadence($0) }
                )) {
                    Text("At launch").tag(UpdateCadence.atLaunch)
                    Text("Weekly").tag(UpdateCadence.weekly)
                    Text("Never").tag(UpdateCadence.never)
                }
                .pickerStyle(.menu)
                Toggle("Start at Mac login", isOn: Binding(
                    get: { launchAtLogin },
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
                LabeledContent("Idle threshold") {
                    HStack(spacing: 6) {
                        // Typed values are clamped to IdlePolicy.idleMinutesRange on commit and save.
                        TextField("Idle threshold", value: $idleMinutesDraft, format: .number)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 58)
                            .accessibilityIdentifier(UnswapAccessibilityID.settingsIdleThreshold)
                            .focused($idleFieldFocused)
                            .onSubmit(commitIdleMinutes)
                            .onChange(of: idleFieldFocused) { _, focused in
                                if !focused { commitIdleMinutes() }
                            }
                            .onChange(of: monitor.idleMinutes) { _, updated in
                                idleMinutesDraft = updated
                            }
                        Text("min")
                            .foregroundStyle(.secondary)
                        Stepper("Idle threshold", value: idleMinutesBinding, in: IdlePolicy.idleMinutesRange, step: 5)
                            .labelsHidden()
                    }
                }
                Text(
                    "Applies to Gradle and Kotlin only. Unswap counts from when it started observing the process."
                )
                .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Clean idle Gradle and Kotlin daemons automatically", isOn: Binding(
                    get: { monitor.autoCleanEnabled },
                    set: { monitor.setAutoClean($0) }
                ))
                .accessibilityIdentifier(UnswapAccessibilityID.settingsAutoCleanToggle)
            } header: {
                Text("Automatic cleanup")
            } footer: {
                Text("""
                Off by default. Only daemons that reach the idle threshold and pass the safety check \
                right before stopping are cleaned. Protected tools are never touched.
                """)
            }
            Section("Protected tools") {
                Toggle("Protect Gradle", isOn: protection(for: .gradle))
                Toggle("Protect Kotlin", isOn: protection(for: .kotlinDaemon))
            }
            Section("Detection only") {
                ForEach(RuleRegistry.standard.optionalRuleIDs, id: \.self) { tool in
                    Toggle(tool.displayName, isOn: detection(for: tool))
                }
            }
            SettingsDataSection(
                monitor: monitor,
                backgroundMode: backgroundModeBinding.wrappedValue,
                launchAtLogin: launchAtLogin,
                resetSettings: resetSettings
            )
        }
        .formStyle(.grouped)
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private var updateHeader: some View {
        VStack(spacing: 8) {
            if let icon = NSApplication.shared.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
            }
            Text("Unswap").font(.title2.weight(.semibold))
            Text("Version \(AppUpdateMonitor.version)").foregroundStyle(.secondary)
            Button("Check for Updates") {
                Task { await monitor.checkForUpdates() }
            }
            .disabled(monitor.updates.checkingManually)
            .accessibilityIdentifier(UnswapAccessibilityID.settingsCheckForUpdates)
            if monitor.updates.checkingManually {
                ProgressView().controlSize(.small).motionActionTransition()
            }
            updateStatusView
                .motionActionTransition()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .motionSpringAnimation(value: monitor.updates.checkingManually)
        .motionSpringAnimation(value: monitor.updates.state)
    }

    private func commitIdleMinutes() {
        let clamped = IdlePolicy.clampedIdleMinutes(idleMinutesDraft)
        idleMinutesDraft = clamped
        guard clamped != monitor.idleMinutes else { return }
        monitor.updateGuardian(
            idleMinutes: clamped,
            protectedTools: monitor.settings.protectedTools,
            disabledRules: monitor.settings.disabledRules
        )
    }

    private var idleMinutesBinding: Binding<Int> {
        Binding {
            monitor.idleMinutes
        } set: {
            monitor.updateGuardian(idleMinutes: $0, protectedTools: monitor.settings.protectedTools,
                                   disabledRules: monitor.settings.disabledRules)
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

    private func resetSettings() throws {
        let service = SMAppService.mainApp
        defer { status = service.status }
        if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
        error = nil
        UserDefaults.standard.removeObject(forKey: BackgroundMode.storageKey)
        monitor.resetGuardianSettings()
        monitor.updates.resetPreferences()
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch monitor.updates.state {
        case .idle:
            EmptyView()
        case .upToDate:
            Label {
                Text("Unswap is up to date.")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(UnswapTone.safe.color)
                    .morphSymbol()
            }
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
                        monitor.updates.skip(version: offer.version)
                    }
                }
            }
        }
    }
}

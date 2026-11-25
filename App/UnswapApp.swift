import AppKit
import ServiceManagement
import SwiftUI
import UnswapCore
import UnswapSystem

@main
struct UnswapApp: App {
    @NSApplicationDelegateAdaptor(UnswapAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @AppStorage(BackgroundMode.storageKey) private var backgroundModeRaw = BackgroundMode.alwaysKeepRunning.rawValue
    @State private var monitor = UnswapMonitor()
    @State private var page: AppPage? = .dashboard
    @State private var selectedProcess: ProcessIdentity?

    private var readyCount: Int {
        monitor.processes?.filter(\.ready).count ?? 0
    }

    private var backgroundMode: BackgroundMode {
        BackgroundMode(rawValue: backgroundModeRaw) ?? .alwaysKeepRunning
    }

    private var backgroundModeBinding: Binding<BackgroundMode> {
        Binding(
            get: { backgroundMode },
            set: { backgroundModeRaw = $0.rawValue }
        )
    }

    var body: some Scene {
        MenuBarExtra {
            menuBarContent
                .onAppear { bindDelegate() }
        } label: {
            MemoryMenuLabel(
                pressure: monitor.current?.pressure,
                pressurePercent: monitor.current?.pressurePercent
            )
        }
        .menuBarExtraStyle(.window)

        Window("Unswap", id: "main") {
            NavigationSplitView {
                sidebarView
            } detail: {
                detailContent
            }
            .onAppear { bindDelegate() }
        }
        .defaultSize(width: 820, height: 500)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button(backgroundMode.keepsRunningOnQuitShortcut ? "Close Window" : "Quit Unswap") {
                    appDelegate.handleQuitShortcut()
                }
                .keyboardShortcut("q", modifiers: .command)
            }
        }
    }

    private var menuBarContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Unswap").font(.headline)
                Spacer()
                BackgroundModePopoverButton(selection: backgroundModeBinding, arrowEdge: .bottom)
                Button {
                    show(.settings)
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("Settings")
                .keyboardShortcut(",", modifiers: .command)
            }
            MemoryStatusView(monitor: monitor)
            Divider()
            guardianSummary
            Divider()
            HStack {
                Button("Open Unswap") { show(.dashboard) }
                    .keyboardShortcut("o", modifiers: .command)
                Spacer()
                Button("Quit Unswap") { appDelegate.quitExplicitly() }
            }
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { monitor.setPanelVisible(true) }
        .onDisappear { monitor.setPanelVisible(false) }
    }

    private var sidebarView: some View {
        List(selection: $page) {
            Label("Dashboard", systemImage: "square.grid.2x2")
                .tag(AppPage.dashboard)
            Label("Development processes", systemImage: "list.bullet.rectangle")
                .badge(readyCount)
                .tag(AppPage.processes)
            Label("History", systemImage: "clock.arrow.circlepath")
                .tag(AppPage.history)
            Label("Memory", systemImage: "memorychip")
                .tag(AppPage.memory)
            Label("Settings", systemImage: "gearshape")
                .tag(AppPage.settings)
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarBottomBar
        }
        .navigationSplitViewColumnWidth(min: 170, ideal: 195, max: 225)
    }

    private var sidebarBottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 14) {
                Button {
                    page = .settings
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .labelStyle(.iconOnly)
                }
                .help("Settings")

                Button {
                    monitor.refreshNow()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .labelStyle(.iconOnly)
                }
                .help("Refresh")

                BackgroundModePopoverButton(selection: backgroundModeBinding, arrowEdge: .top)

                Spacer()

                Button {
                    appDelegate.quitExplicitly()
                } label: {
                    Label("Quit Unswap", systemImage: "power")
                        .labelStyle(.iconOnly)
                }
                .help("Quit Unswap")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch page ?? .dashboard {
        case .dashboard:
            DashboardView(
                monitor: monitor,
                onOpenProcesses: { page = .processes },
                onOpenMemory: { page = .memory },
                onOpenHistory: { page = .history }
            )
        case .processes:
            GuardianProcessList(monitor: monitor, selected: $selectedProcess)
                .navigationTitle("Development processes")
        case .history:
            CleanupHistoryView(monitor: monitor)
                .navigationTitle("History")
        case .memory:
            Form {
                Section { MemoryStatusView(monitor: monitor) }
            }
            .formStyle(.grouped)
            .navigationTitle("Memory")
        case .settings:
            AppSettingsView(monitor: monitor)
                .navigationTitle("Settings")
        }
    }

    private var guardianSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Development processes").font(.headline)
                Spacer()
                if let count = monitor.processes?.count, count > 0 {
                    Text(verbatim: "\(count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if let rows = monitor.processes, !rows.isEmpty {
                if readyCount > 0 {
                    Text("\(readyCount) meet cleanup criteria")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ForEach(rows.prefix(4)) { row in
                    Button {
                        selectedProcess = row.id
                        show(.processes)
                    } label: {
                        GuardianProcessRow(process: row, compact: true)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                GuardianEmptyState(failed: monitor.processScanFailed, loaded: monitor.processes != nil)
            }
        }
    }

    private func bindDelegate() {
        appDelegate.openMainWindow = { show(.dashboard) }
    }

    private func show(_ page: AppPage) {
        self.page = page
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

private enum AppPage: Hashable {
    case dashboard
    case processes
    case history
    case memory
    case settings
}

private struct AppSettingsView: View {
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

import AppKit
import ServiceManagement
import SwiftUI
import UnswapCore

@main
struct UnswapApp: App {
    @Environment(\.openWindow) private var openWindow
    @State private var monitor = UnswapMonitor()
    @State private var page: AppPage? = .processes
    @State private var selectedProcess: ProcessIdentity?

    var body: some Scene {
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Unswap").font(.headline)
                    Spacer()
                    Button {
                        show(.settings)
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                    }
                    .help("Settings")
                }
                MemoryStatusView(monitor: monitor)
                Divider()
                guardianSummary
                Divider()
                HStack {
                    Button("Open Unswap") { show(.processes) }
                    Spacer()
                    Button("Quit Unswap") { NSApp.terminate(nil) }
                }
            }
            .padding(16)
            .frame(width: 360)
            .onAppear { monitor.setPanelVisible(true) }
            .onDisappear { monitor.setPanelVisible(false) }
        } label: {
            MemoryMenuLabel(pressure: monitor.current?.pressure)
        }
        .menuBarExtraStyle(.window)

        Window("Unswap", id: "main") {
            NavigationSplitView {
                List(selection: $page) {
                    Label("Development processes", systemImage: "list.bullet.rectangle").tag(AppPage.processes)
                    Label("Memory", systemImage: "memorychip").tag(AppPage.memory)
                    Label("Settings", systemImage: "gearshape").tag(AppPage.settings)
                }
                .navigationSplitViewColumnWidth(150)
            } detail: {
                switch page ?? .processes {
                case .processes:
                    GuardianProcessList(monitor: monitor, selected: $selectedProcess)
                        .navigationTitle("Development processes")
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
        }
        .defaultSize(width: 640, height: 420)
        .defaultLaunchBehavior(.suppressed)
    }

    private var guardianSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Development processes").font(.headline)
            if let rows = monitor.processes, !rows.isEmpty {
                let ready = rows.filter(\.ready).count
                if ready > 0 {
                    Text("\(ready) meet cleanup criteria").foregroundStyle(.secondary)
                }
                ForEach(rows.prefix(3)) { row in
                    Button {
                        selectedProcess = row.id
                        show(.processes)
                    } label: {
                        GuardianProcessRow(process: row)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                GuardianEmptyState(failed: monitor.processScanFailed, loaded: monitor.processes != nil)
            }
        }
    }

    private func show(_ page: AppPage) {
        self.page = page
        openWindow(id: "main")
        NSApp.activate()
    }
}

private enum AppPage: Hashable {
    case processes
    case memory
    case settings
}

private struct AppSettingsView: View {
    let monitor: UnswapMonitor
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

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
}

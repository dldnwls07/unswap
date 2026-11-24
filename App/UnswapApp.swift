import AppKit
import ServiceManagement
import SwiftUI

@main
struct UnswapApp: App {
    @Environment(\.openWindow) private var openWindow
    @State private var memory = MemoryMonitor()
    @State private var page: AppPage? = .memory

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
                MemoryStatusView(monitor: memory)
                Divider()
                HStack {
                    Button("Open Unswap") { show(.memory) }
                    Spacer()
                    Button("Quit Unswap") { NSApp.terminate(nil) }
                }
            }
            .padding(16)
            .frame(width: 360)
            .onAppear { memory.setPanelVisible(true) }
            .onDisappear { memory.setPanelVisible(false) }
        } label: {
            MemoryMenuLabel(pressure: memory.current?.pressure)
        }
        .menuBarExtraStyle(.window)

        Window("Unswap", id: "main") {
            NavigationSplitView {
                List(selection: $page) {
                    Label("Memory", systemImage: "memorychip").tag(AppPage.memory)
                    Label("Settings", systemImage: "gearshape").tag(AppPage.settings)
                }
                .navigationSplitViewColumnWidth(150)
            } detail: {
                switch page ?? .memory {
                case .memory:
                    Form {
                        Section { MemoryStatusView(monitor: memory) }
                    }
                    .formStyle(.grouped)
                    .navigationTitle("Memory")
                case .settings:
                    LoginSettingsView()
                        .navigationTitle("Settings")
                }
            }
        }
        .defaultSize(width: 640, height: 420)
        .defaultLaunchBehavior(.suppressed)
    }

    private func show(_ page: AppPage) {
        self.page = page
        openWindow(id: "main")
        NSApp.activate()
    }
}

private enum AppPage: Hashable {
    case memory
    case settings
}

private struct LoginSettingsView: View {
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
        }
        .formStyle(.grouped)
        .onAppear { status = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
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

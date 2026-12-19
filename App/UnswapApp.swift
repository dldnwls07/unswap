import AppKit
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
        } label: {
            MemoryMenuLabel(
                pressure: monitor.current?.pressure,
                pressurePercent: monitor.current?.pressurePercent
            )
            .opacity(monitor.isPaused ? 0.4 : 1)
            // Finder can reopen the app before either window appears.
            .onAppear { bindDelegate() }
        }
        .menuBarExtraStyle(.window)

        Window("Unswap", id: "main") {
            NavigationSplitView {
                sidebarView
            } detail: {
                detailContent
            }
            .firstRunOnboardingSheet(monitor: monitor)
            .reportsLiveSurface(.mainWindow, to: monitor)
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
                HStack(spacing: 12) {
                    BackgroundModePopoverButton(selection: backgroundModeBinding, arrowEdge: .bottom)
                    Button {
                        show(.dashboard)
                    } label: {
                        Label("Open Unswap", systemImage: "macwindow")
                            .labelStyle(.iconOnly)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .help("Open Unswap")
                    .keyboardShortcut("o", modifiers: .command)

                    Divider()
                        .frame(height: 12)

                    Button {
                        appDelegate.quitExplicitly()
                    } label: {
                        Label("Quit Unswap", systemImage: "power")
                            .labelStyle(.iconOnly)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .help("Quit Unswap")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
            }
            if monitor.isPaused { pausedBanner }
            MemoryStatusView(monitor: monitor)
            Divider()
            guardianSummary
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { monitor.setVisible(true, surface: .panel) }
        .onDisappear { monitor.setVisible(false, surface: .panel) }
    }

    private var sidebarView: some View {
        List(selection: $page) {
            Label("Dashboard", systemImage: "square.grid.2x2")
                .tag(AppPage.dashboard)
            Label("Development processes", systemImage: "list.bullet.rectangle")
                .badge(readyCount)
                .tag(AppPage.processes)
            Label("Caches", systemImage: "internaldrive")
                .tag(AppPage.caches)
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
                    NSWorkspace.shared.open(bugReportURL)
                } label: {
                    Label("Report a Bug", systemImage: "ladybug")
                        .labelStyle(.iconOnly)
                }
                .help("Report a Bug")

                pauseButton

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
                onOpenCaches: { page = .caches },
                onOpenMemory: { page = .memory },
                onOpenHistory: { page = .history }
            )
        case .processes:
            GuardianProcessList(monitor: monitor, selected: $selectedProcess)
                .navigationTitle("Development processes")
        case .caches:
            CachesView(monitor: monitor, onOpenProcesses: { page = .processes })
                .navigationTitle("Caches")
        case .history:
            CleanupHistoryView(monitor: monitor)
                .navigationTitle("History")
        case .memory:
            Form {
                Section { MemoryStatusView(monitor: monitor, chartHeight: 112) }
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
            if monitor.scanDelayed {
                Label("Scan delayed", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil {
                GuardianCleanupBanner(
                    singleResult: monitor.lastCleanupResult,
                    batchSummary: monitor.lastBatchSummary,
                    compact: true
                ) { monitor.dismissCleanupResult() }
            }
            if let rows = monitor.processes, !rows.isEmpty {
                if readyCount > 0 {
                    HStack {
                        Text("\(readyCount) meet cleanup criteria")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if monitor.cleaningBatch {
                            StoppingIndicator().font(.caption)
                        } else {
                            Button("Clean ready (\(readyCount))") {
                                Task { await monitor.cleanAllReady() }
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                            .disabled(!monitor.canClean)
                        }
                    }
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

extension UnswapApp {
    private var pauseButton: some View {
        Button {
            monitor.setPaused(!monitor.isPaused)
        } label: {
            if monitor.isPaused {
                Label("Resume Scanning", systemImage: "play.fill")
                    .labelStyle(.iconOnly)
            } else {
                Label("Pause Scanning", systemImage: "pause.fill")
                    .labelStyle(.iconOnly)
            }
        }
        .help(monitor.isPaused ? "Resume Scanning" : "Pause Scanning")
    }

    private var pausedBanner: some View {
        HStack {
            Label("Scanning paused", systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Resume") { monitor.setPaused(false) }
                .buttonStyle(.link)
                .font(.caption)
        }
    }

    /// Opens the bug template prefilled with version info only; never process, path, or serial data.
    private var bugReportURL: URL {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        var components = URLComponents(string: "https://github.com/\(UpdatePolicy.defaultRepository)/issues/new")!
        components.queryItems = [
            URLQueryItem(name: "template", value: "bug.yml"),
            URLQueryItem(name: "version", value: "\(version) (\(build))"),
            URLQueryItem(
                name: "environment",
                value: "macOS \(monitor.hardware.osVersion) · \(monitor.hardware.chipName)"
            )
        ]
        return components.url!
    }
}

private enum AppPage: Hashable {
    case dashboard
    case processes
    case caches
    case history
    case memory
    case settings
}

/// Counts a window as live only while it is active, so a main window left behind other apps polls at 30 s.
private struct LiveSurfaceReporter: ViewModifier {
    @Environment(\.appearsActive) private var appearsActive
    let monitor: UnswapMonitor
    let surface: LiveSurface

    func body(content: Content) -> some View {
        content
            .onChange(of: appearsActive, initial: true) { _, active in monitor.setVisible(active, surface: surface) }
            .onDisappear { monitor.setVisible(false, surface: surface) }
    }
}

extension View {
    func reportsLiveSurface(_ surface: LiveSurface, to monitor: UnswapMonitor) -> some View {
        modifier(LiveSurfaceReporter(monitor: monitor, surface: surface))
    }
}

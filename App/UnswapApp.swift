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
            .motionStateAnimation(value: monitor.isPaused)
            .accessibilityIdentifier(UnswapAccessibilityID.menuBarLabel)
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
            .frame(minWidth: 760, minHeight: 480)
            .firstRunOnboardingSheet(monitor: monitor)
            .reportsLiveSurface(.mainWindow, to: monitor)
        }
        .defaultSize(width: 820, height: 500)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { show(.settings) }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .appTermination) {
                Button(backgroundMode.keepsRunningOnQuitShortcut ? "Close Window" : "Quit Unswap") {
                    appDelegate.handleQuitShortcut()
                }
                .keyboardShortcut("q", modifiers: .command)
                if backgroundMode.keepsRunningOnQuitShortcut {
                    Button("Quit Unswap") { appDelegate.quitExplicitly() }
                        .keyboardShortcut("q", modifiers: [.command, .option])
                }
            }
            CommandGroup(after: .toolbar) {
                Button("Refresh Caches") { monitor.refreshCaches() }
                    .keyboardShortcut("r", modifiers: .command)
                Divider()
                Button("Dashboard") { show(.dashboard) }.keyboardShortcut("1", modifiers: .command)
                Button("Development processes") { show(.processes) }.keyboardShortcut("2", modifiers: .command)
                Button("Caches") { show(.caches) }.keyboardShortcut("3", modifiers: .command)
                Button("History") { show(.history) }.keyboardShortcut("4", modifiers: .command)
                Button("Memory") { show(.memory) }.keyboardShortcut("5", modifiers: .command)
            }
        }
    }

    private var menuBarContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Unswap").font(.headline)
                Spacer()
                GlassControlGroup(spacing: 10, horizontalPadding: 10, verticalPadding: 4) {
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
                    .accessibilityIdentifier(UnswapAccessibilityID.menuBarOpenMain)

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
                    .accessibilityIdentifier(UnswapAccessibilityID.menuBarQuit)
                }
                .buttonStyle(IconControlButtonStyle())
                .foregroundStyle(.secondary)
            }
            if monitor.isPaused { pausedBanner.motionBannerTransition() }
            MemoryStatusView(monitor: monitor)
            Divider()
            guardianSummary
        }
        .padding(14)
        .frame(width: 340)
        .motionSpringAnimation(value: monitor.isPaused)
        .onAppear { monitor.setVisible(true, surface: .panel) }
        .onDisappear { monitor.setVisible(false, surface: .panel) }
    }

    private var sidebarView: some View {
        List(selection: $page) {
            Label("Dashboard", systemImage: "square.grid.2x2")
                .tag(AppPage.dashboard)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarDashboard)
            Label("Development processes", systemImage: "list.bullet.rectangle")
                .badge(readyCount)
                .tag(AppPage.processes)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarProcesses)
            Label("Caches", systemImage: "internaldrive")
                .tag(AppPage.caches)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarCaches)
            Label("History", systemImage: "clock.arrow.circlepath")
                .tag(AppPage.history)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarHistory)
            Label("Memory", systemImage: "memorychip")
                .tag(AppPage.memory)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarMemory)
            Label("Settings", systemImage: "gearshape")
                .tag(AppPage.settings)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarSettings)
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarBottomBar
        }
        .navigationSplitViewColumnWidth(min: 170, ideal: 195, max: 225)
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
    private var sidebarBottomBar: some View {
        SidebarFooterBar {
            Button {
                page = .settings
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .labelStyle(.iconOnly)
            }
            .help("Settings")
            .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterSettings)

            Button {
                NSWorkspace.shared.open(bugReportURL)
            } label: {
                Label("Report a Bug", systemImage: "ladybug")
                    .labelStyle(.iconOnly)
            }
            .help("Report a Bug")
            .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterBugReport)

            pauseButton

            Spacer()

            Button {
                appDelegate.quitExplicitly()
            } label: {
                Label("Quit Unswap", systemImage: "power")
                    .labelStyle(.iconOnly)
            }
            .help("Quit Unswap")
            .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterQuit)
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
                        .rollingNumber(value: count)
                }
            }
            if monitor.scanDelayed {
                ScanDelayedBanner(compact: true).motionBannerTransition()
            }
            if monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil {
                GuardianCleanupBanner(
                    singleResult: monitor.lastCleanupResult,
                    batchSummary: monitor.lastBatchSummary,
                    compact: true
                ) { monitor.dismissCleanupResult() }
                .motionBannerTransition()
            }
            if let rows = monitor.processes, !rows.isEmpty {
                if readyCount > 0 {
                    HStack {
                        Text("\(readyCount) ready to clean")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .rollingNumber(value: readyCount)
                        Spacer()
                        if monitor.cleaningBatch {
                            StoppingIndicator().font(.caption).motionActionTransition()
                        } else {
                            Button("Clean ready (\(readyCount))") {
                                Task { await monitor.cleanAllReady() }
                            }
                            .unswapControlButtonStyle()
                            .controlSize(.small)
                            .font(.caption)
                            .disabled(!monitor.canClean)
                            .accessibilityIdentifier(UnswapAccessibilityID.menuBarCleanReady)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .calmSurface(tone: .safe)
                    .motionBannerTransition()
                }
                ForEach(rows.prefix(4)) { row in
                    Button {
                        selectedProcess = row.id
                        show(.processes)
                    } label: {
                        GuardianProcessRow(process: row, compact: true)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(InteractiveRowButtonStyle(cornerRadius: 8))
                }
                if rows.count > 4 {
                    Button("View all \(rows.count) processes") {
                        show(.processes)
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            } else {
                GuardianEmptyState(failed: monitor.processScanFailed, loaded: monitor.processes != nil, compact: true)
            }
        }
        .motionSpringAnimation(value: readyCount > 0)
        .motionSpringAnimation(value: monitor.scanDelayed)
        .motionSpringAnimation(value: monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil)
        .motionStateAnimation(value: monitor.processes != nil)
    }

    private var pauseButton: some View {
        Button {
            monitor.setPaused(!monitor.isPaused)
        } label: {
            Label(
                monitor.isPaused ? "Resume Scanning" : "Pause Scanning",
                systemImage: monitor.isPaused ? "play.fill" : "pause.fill"
            )
            .labelStyle(.iconOnly)
            .morphSymbol()
        }
        .motionStateAnimation(value: monitor.isPaused)
        .help(monitor.isPaused ? "Resume Scanning" : "Pause Scanning")
        .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterPauseToggle)
    }

    private var pausedBanner: some View {
        PausedScanBanner(resumeAccessibilityID: UnswapAccessibilityID.menuBarResume) {
            monitor.setPaused(false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .calmSurface(tone: .caution)
        .accessibilityIdentifier(UnswapAccessibilityID.menuBarPausedBanner)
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

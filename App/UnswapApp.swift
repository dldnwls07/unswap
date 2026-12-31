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
    @State private var revealRequest: ProcessRevealRequest?
    @State private var showProcessInspector = true
    @State private var showCacheInspector = true
    @State private var mainWindowOpen = false

    private var backgroundMode: BackgroundMode {
        BackgroundMode(rawValue: backgroundModeRaw) ?? .alwaysKeepRunning
    }

    private var backgroundModeBinding: Binding<BackgroundMode> {
        Binding(
            get: { backgroundMode },
            set: { backgroundModeRaw = $0.rawValue }
        )
    }

    private var bugReportURL: URL {
        Self.makeBugReportURL(hardware: monitor.hardware)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverContent(
                monitor: monitor,
                backgroundMode: backgroundModeBinding,
                onShowPage: { show($0) },
                onRevealProcess: { id in
                    revealRequest = ProcessRevealRequest(id: id)
                    selectedProcess = id
                    show(.processes)
                },
                onQuit: { appDelegate.quitExplicitly() }
            )
        } label: {
            MenuBarStatusLabel(monitor: monitor)
                .accessibilityIdentifier(UnswapAccessibilityID.menuBarLabel)
                // Finder can reopen the app before either window appears.
                .onAppear { bindDelegate() }
        }
        .menuBarExtraStyle(.window)

        Window("Unswap", id: "main") {
            // A closed Window keeps its NSWindow, and its content kept redrawing on every scan (about 75 MB of
            // graphics memory each time). The content exists only while the window is open: the page and
            // inspectors (state here in UnswapApp) come back on reopen, list filters and search reset.
            ZStack {
                if mainWindowOpen {
                    NavigationSplitView {
                        SidebarView(
                            monitor: monitor,
                            page: $page,
                            backgroundMode: backgroundMode,
                            onOpenBugReport: { NSWorkspace.shared.open(bugReportURL) },
                            onQuit: { appDelegate.quitExplicitly() }
                        )
                    } detail: {
                        detailContent
                    }
                    .firstRunOnboardingSheet(monitor: monitor)
                }
            }
            .frame(minWidth: 780, minHeight: 480)
            .onAppear { mainWindowOpen = true }
            .onDisappear { mainWindowOpen = false }
            .reportsLiveSurface(.mainWindow, to: monitor)
        }
        .defaultSize(width: 880, height: 500)
        .defaultLaunchBehavior(.suppressed)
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
                Button("Refresh Caches") { monitor.cacheMonitor.refreshCaches() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(page != .caches || monitor.cacheMonitor.isRefreshingCaches
                        || monitor.cacheMonitor.isCleaningCaches)
                Button(monitor.isPaused ? "Resume Scanning" : "Pause Scanning") {
                    monitor.setPaused(!monitor.isPaused)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Toggle Inspector") { toggleInspector() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .disabled(page != .processes && page != .caches)
                Divider()
                Button("Dashboard") { show(.dashboard) }.keyboardShortcut("1", modifiers: .command)
                Button("Development processes") { show(.processes) }.keyboardShortcut("2", modifiers: .command)
                Button("Caches") { show(.caches) }.keyboardShortcut("3", modifiers: .command)
                Button("History") { show(.history) }.keyboardShortcut("4", modifiers: .command)
                Button("Memory") { show(.memory) }.keyboardShortcut("5", modifiers: .command)
            }
            CommandGroup(after: .help) {
                Button("Report a Bug") {
                    NSWorkspace.shared.open(bugReportURL)
                }
            }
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
            GuardianProcessList(
                monitor: monitor,
                selected: $selectedProcess,
                revealRequest: $revealRequest,
                showInspector: $showProcessInspector
            )
            .navigationTitle("Development processes")
        case .caches:
            CachesView(
                monitor: monitor,
                onOpenProcesses: { page = .processes },
                showInspector: $showCacheInspector
            )
            .navigationTitle("Caches")
        case .history:
            CleanupHistoryView(monitor: monitor, onOpenSettings: { page = .settings })
                .navigationTitle("History")
        case .memory:
            Form {
                if monitor.isPaused {
                    Section {
                        PausedScanBanner { monitor.setPaused(false) }
                            .motionBannerTransition()
                    }
                }
                Section { MemoryStatusView(monitor: monitor, chartHeight: 112) }
                MemoryByToolSection(monitor: monitor) { page = .processes }
            }
            .formStyle(.grouped)
            .motionSpringAnimation(value: monitor.isPaused)
            .navigationTitle("Memory")
        case .settings:
            AppSettingsView(monitor: monitor)
                .navigationTitle("Settings")
        }
    }

    private func toggleInspector() {
        switch page {
        case .processes:
            showProcessInspector.toggle()
        case .caches:
            showCacheInspector.toggle()
        default:
            break
        }
    }

    private func bindDelegate() {
        appDelegate.openMainWindow = { show(.dashboard) }
        appDelegate.showPage = { show($0) }
        if let pending = appDelegate.pendingPage {
            appDelegate.pendingPage = nil
            appDelegate.pendingOpenMainWindow = false
            show(pending)
        } else if appDelegate.pendingOpenMainWindow {
            appDelegate.pendingOpenMainWindow = false
            show(.dashboard)
        }
    }

    private func show(_ page: AppPage) {
        self.page = page
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Opens the bug template prefilled with version info only; never process, path, or serial data.
    private static func makeBugReportURL(hardware: HardwareSummary) -> URL {
        let baseURLString = "https://github.com/\(UpdatePolicy.defaultRepository)/issues/new"
        let fallback = URL(fileURLWithPath: "/")
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = info?["CFBundleVersion"] as? String ?? "unknown"
        guard var components = URLComponents(string: baseURLString) else {
            return URL(string: baseURLString) ?? fallback
        }
        components.queryItems = [
            URLQueryItem(name: "template", value: "bug.yml"),
            URLQueryItem(name: "version", value: "\(version) (\(build))"),
            URLQueryItem(
                name: "environment",
                value: "macOS \(hardware.osVersion) · \(hardware.chipName)"
            )
        ]
        return components.url ?? URL(string: baseURLString) ?? fallback
    }
}

enum AppPage: Hashable {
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
            // A reopened window can come back with appearsActive unchanged, so onChange alone would leave it hidden.
            .onAppear { monitor.setVisible(appearsActive, surface: surface) }
            .onDisappear { monitor.setVisible(false, surface: surface) }
    }
}

extension View {
    func reportsLiveSurface(_ surface: LiveSurface, to monitor: UnswapMonitor) -> some View {
        modifier(LiveSurfaceReporter(monitor: monitor, surface: surface))
    }
}

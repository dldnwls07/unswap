import SwiftUI

/// Controls whether Unswap stays running in the menu bar when closing windows or pressing Cmd+Q.
enum BackgroundMode: String, CaseIterable, Identifiable, Sendable {
    case alwaysKeepRunning
    case closeWindowOnly
    case allowSystemQuit

    static let storageKey = "unswap.backgroundMode"

    static var current: BackgroundMode {
        let raw = UserDefaults.standard.string(forKey: storageKey)
        return raw.flatMap(BackgroundMode.init(rawValue:)) ?? .alwaysKeepRunning
    }

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .alwaysKeepRunning: "On"
        case .closeWindowOnly: "Window close only"
        case .allowSystemQuit: "Off"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .alwaysKeepRunning: "Keep running in the menu bar on Cmd+Q and Cmd+W (Option+Cmd+Q to quit)"
        case .closeWindowOnly: "Keep running when closing windows (Cmd+W), but quit on Cmd+Q"
        case .allowSystemQuit: "Allow quitting normally with Cmd+Q or when closing the last window"
        }
    }

    var statusSymbol: String {
        switch self {
        case .alwaysKeepRunning: "pin.fill"
        case .closeWindowOnly: "pin"
        case .allowSystemQuit: "pin.slash"
        }
    }

    var helpLabel: LocalizedStringKey {
        switch self {
        case .alwaysKeepRunning: "Background mode: On"
        case .closeWindowOnly: "Background mode: Window close only"
        case .allowSystemQuit: "Background mode: Off"
        }
    }

    var keepsRunningOnQuitShortcut: Bool {
        self == .alwaysKeepRunning
    }

    var keepsRunningAfterClosingWindow: Bool {
        self != .allowSystemQuit
    }
}

/// Three-option selector matching the menu-bar utility card layout (active indicator dot + title + description).
struct BackgroundModePicker: View {
    @Binding var selection: BackgroundMode
    var showsHeader = false
    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if showsHeader {
                Text("Background mode")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(UnswapTokens.secondaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(BackgroundMode.allCases) { mode in
                modeRow(for: mode)
            }
        }
        .animation(UnswapMotion.snappySpring(reduceMotion: reduceMotion), value: selection)
    }

    private func modeRow(for mode: BackgroundMode) -> some View {
        let isSelected = selection == mode
        return Button {
            withAnimation(UnswapMotion.snappySpring(reduceMotion: reduceMotion)) {
                selection = mode
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    if isSelected {
                        Circle().fill(Color.primary)
                            .motionMatchedGeometry(id: "activeDot", in: selectionNamespace, reduceMotion: reduceMotion)
                    }
                }
                .frame(width: 6, height: 6)
                .padding(.top, 6)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(mode.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Image(systemName: mode.statusSymbol)
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    Text(mode.summary)
                        .font(.subheadline)
                        .foregroundStyle(UnswapTokens.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background {
                if isSelected {
                    UnswapTokens.Shape.card().fill(Color.primary.opacity(0.08))
                        .motionMatchedGeometry(id: "activeCard", in: selectionNamespace, reduceMotion: reduceMotion)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(InteractiveRowButtonStyle(cornerRadius: 8, showsHoverBackground: !isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Compact borderless icon trigger that opens a `BackgroundModePicker` popover.
struct BackgroundModePopoverButton: View {
    @Binding var selection: BackgroundMode
    let arrowEdge: Edge
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label("Background mode", systemImage: selection.statusSymbol)
                .labelStyle(.iconOnly)
                .morphSymbol()
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(IconControlButtonStyle())
        .motionStateAnimation(value: selection)
        .help(selection.helpLabel)
        .accessibilityValue(Text(selection.title))
        .accessibilityIdentifier(UnswapAccessibilityID.menuBarBackgroundMode)
        .popover(isPresented: $isPresented, arrowEdge: arrowEdge) {
            BackgroundModePicker(selection: $selection, showsHeader: true)
                .frame(width: 290)
                .padding(8)
        }
    }
}

struct SidebarView: View {
    let monitor: UnswapMonitor
    @Binding var page: AppPage?
    let backgroundMode: BackgroundMode
    let onOpenBugReport: () -> Void
    let onQuit: () -> Void

    private var quitHelp: LocalizedStringKey {
        backgroundMode.keepsRunningOnQuitShortcut ? "Quit Unswap (⌥⌘Q)" : "Quit Unswap (⌘Q)"
    }

    var body: some View {
        List(selection: $page) {
            Label("Dashboard", systemImage: "square.grid.2x2")
                .tag(AppPage.dashboard)
                .accessibilityIdentifier(UnswapAccessibilityID.sidebarDashboard)
            Label("Development processes", systemImage: "list.bullet.rectangle")
                .badge(monitor.readyCount)
                // The badge alone read as "1 Development processes"; say what the number counts.
                .accessibilityLabel(Text("Development processes"))
                .accessibilityValue(
                    monitor.readyCount > 0 ? Text("\(monitor.readyCount) ready to clean") : Text(verbatim: "")
                )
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
        .navigationSplitViewColumnWidth(min: 230, ideal: 240, max: 265)
    }

    private var sidebarBottomBar: some View {
        SidebarFooterBar {
            Button {
                page = .settings
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .labelStyle(.iconOnly)
            }
            .help("Settings (⌘,)")
            .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterSettings)

            Button(action: onOpenBugReport) {
                Label("Report a Bug", systemImage: "ladybug")
                    .labelStyle(.iconOnly)
            }
            .help("Report a Bug")
            .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterBugReport)

            pauseButton

            Spacer()

            Button(action: onQuit) {
                Label("Quit Unswap", systemImage: "power")
                    .labelStyle(.iconOnly)
            }
            .help(quitHelp)
            .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterQuit)
        }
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
        .help(monitor.isPaused ? "Resume Scanning (⇧⌘P)" : "Pause Scanning (⇧⌘P)")
        .accessibilityIdentifier(UnswapAccessibilityID.sidebarFooterPauseToggle)
    }
}

import AppKit
import SwiftUI
import UnswapCore

/// Single source of truth for semantic status colors across the Unswap app.
enum UnswapTone: Hashable, Sendable {
    case safe
    case caution
    case critical
    case protected
    case neutral

    var color: Color {
        switch self {
        case .safe: Self.safeColor
        case .caution: Self.cautionColor
        case .critical: Self.criticalColor
        case .protected: Self.protectedColor
        case .neutral: .secondary
        }
    }

    private static let safeColor = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.40, green: 0.85, blue: 0.56, alpha: 1)
            : NSColor(srgbRed: 0.08, green: 0.45, blue: 0.24, alpha: 1)
    })
    private static let cautionColor = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.98, green: 0.72, blue: 0.32, alpha: 1)
            : NSColor(srgbRed: 0.60, green: 0.34, blue: 0.00, alpha: 1)
    })
    private static let criticalColor = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 1.00, green: 0.50, blue: 0.48, alpha: 1)
            : NSColor(srgbRed: 0.68, green: 0.14, blue: 0.16, alpha: 1)
    })
    private static let protectedColor = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.52, green: 0.74, blue: 1.00, alpha: 1)
            : NSColor(srgbRed: 0.14, green: 0.38, blue: 0.72, alpha: 1)
    })

    var calloutFill: Color { color.opacity(0.08) }
    var badgeFill: Color { color.opacity(0.14) }
    var borderTint: Color { color.opacity(0.18) }
}

/// Shared layout, shape, motion, and memory palette tokens for Unswap's Calm Design system.
enum UnswapTokens {
    enum Spacing {
        static let tight: CGFloat = 4
        static let small: CGFloat = 6
        static let medium: CGFloat = 8
        static let row: CGFloat = 10
        static let section: CGFloat = 14
        static let panel: CGFloat = 16
        static let sheet: CGFloat = 24
    }

    /// Gray text people need to read. The system `.secondary` measured about 3:1 in the menu bar panel.
    /// Set it on the text itself: on a container it also recolors buttons, links and dividers.
    static let secondaryText: some ShapeStyle = HierarchicalShapeStyle.primary.opacity(0.65)

    enum Size {
        /// Smallest clickable area for custom buttons (HIG macOS minimum is 20 pt).
        static let hitTarget: CGFloat = 24
    }

    enum Radius {
        static let chart: CGFloat = 6
        static let card: CGFloat = 8
        static let group: CGFloat = 10
    }

    enum Shape {
        static func card(_ radius: CGFloat = Radius.card) -> RoundedRectangle {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
        }
    }

    enum MemoryPalette {
        static let appMemory = Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark ? NSColor(srgbRed: 0.36, green: 0.80, blue: 0.94, alpha: 1)
                : NSColor(srgbRed: 0.00, green: 0.48, blue: 0.68, alpha: 1)
        })
        static let wiredMemory = Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark ? NSColor(srgbRed: 0.98, green: 0.66, blue: 0.28, alpha: 1)
                : NSColor(srgbRed: 0.72, green: 0.38, blue: 0.00, alpha: 1)
        })
        static let compressedMemory = Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark ? NSColor(srgbRed: 0.76, green: 0.54, blue: 0.96, alpha: 1)
                : NSColor(srgbRed: 0.46, green: 0.22, blue: 0.74, alpha: 1)
        })
        static let availableMemory = Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dark ? NSColor(white: 0.48, alpha: 1) : NSColor(white: 0.50, alpha: 1)
        })

        static func pressureNSColor(for pressure: MemoryStats.Pressure, dark: Bool) -> NSColor {
            switch (pressure, dark) {
            case (.normal, true): NSColor(srgbRed: 0.47, green: 0.89, blue: 0.65, alpha: 1)
            case (.warning, true): NSColor(srgbRed: 0.96, green: 0.84, blue: 0.42, alpha: 1)
            case (.critical, true): NSColor(srgbRed: 1.00, green: 0.59, blue: 0.58, alpha: 1)
            case (.normal, false): NSColor(srgbRed: 0.09, green: 0.40, blue: 0.24, alpha: 1)
            case (.warning, false): NSColor(srgbRed: 0.47, green: 0.33, blue: 0.00, alpha: 1)
            case (.critical, false): NSColor(srgbRed: 0.62, green: 0.17, blue: 0.20, alpha: 1)
            }
        }
    }
}

/// Stable accessibility identifiers for UI automation and agentic inspection (`docs/design-system.md`).
enum UnswapAccessibilityID {
    static let menuBarLabel = "unswap.menuBar.label"
    static let menuBarBackgroundMode = "unswap.menuBar.backgroundMode"
    static let menuBarOpenMain = "unswap.menuBar.openMain"
    static let menuBarQuit = "unswap.menuBar.quit"
    static let menuBarPausedBanner = "unswap.menuBar.pausedBanner"
    static let menuBarResume = "unswap.menuBar.resume"
    static let menuBarCleanReady = "unswap.menuBar.cleanReady"
    static let menuBarCleanReadyConfirm = "unswap.menuBar.cleanReady.confirm"
    static let menuBarCleanReadyCancel = "unswap.menuBar.cleanReady.cancel"
    static let menuBarCleanupDismiss = "unswap.menuBar.cleanupBanner.dismiss"
    static let menuBarViewAllProcesses = "unswap.menuBar.viewAllProcesses"
    static let menuBarOpenCaches = "unswap.menuBar.openCaches"

    static let sidebarDashboard = "unswap.sidebar.dashboard"
    static let sidebarProcesses = "unswap.sidebar.processes"
    static let sidebarCaches = "unswap.sidebar.caches"
    static let sidebarHistory = "unswap.sidebar.history"
    static let sidebarMemory = "unswap.sidebar.memory"
    static let sidebarSettings = "unswap.sidebar.settings"
    static let sidebarFooterSettings = "unswap.sidebar.footer.settings"
    static let sidebarFooterBugReport = "unswap.sidebar.footer.bugReport"
    static let sidebarFooterPauseToggle = "unswap.sidebar.footer.pauseToggle"
    static let sidebarFooterQuit = "unswap.sidebar.footer.quit"

    static let dashboardViewProcesses = "unswap.dashboard.viewProcesses"
    static let dashboardViewCaches = "unswap.dashboard.viewCaches"
    static let dashboardViewHistory = "unswap.dashboard.viewHistory"
    static let dashboardViewMemory = "unswap.dashboard.viewMemory"

    static let processesCleanReady = "unswap.processes.cleanReady"
    static let processesCleanReadyConfirm = "unswap.processes.cleanReady.confirm"
    static let processesCleanReadyCancel = "unswap.processes.cleanReady.cancel"
    static let processesCleanupDismiss = "unswap.processes.cleanupBanner.dismiss"
    static let processesFilter = "unswap.processes.filter"
    static let processesSort = "unswap.processes.sort"
    static let processesToggleInspector = "unswap.processes.toggleInspector"
    static let processInspectorVerdict = "unswap.processInspector.verdict"
    static let processInspectorProtectToggle = "unswap.processInspector.protectToggle"
    static let processInspectorRevealFolder = "unswap.processInspector.revealFolder"
    static let processInspectorClean = "unswap.processInspector.clean"
    static let processInspectorConfirmStop = "unswap.processInspector.confirmStop"
    static let processInspectorCancelStop = "unswap.processInspector.cancelStop"

    static let cachesFilter = "unswap.caches.filter"
    static let cachesSort = "unswap.caches.sort"
    static let cachesCleanSafe = "unswap.caches.cleanSafe"
    static let cachesCleanSafeConfirm = "unswap.caches.cleanSafe.confirm"
    static let cachesCleanSafeCancel = "unswap.caches.cleanSafe.cancel"
    static let cachesRefresh = "unswap.caches.refresh"
    static let cachesEmptyRefresh = "unswap.caches.emptyRefresh"
    static let cachesToggleInspector = "unswap.caches.toggleInspector"
    static let cachesOutcomeDismiss = "unswap.caches.outcomeBanner.dismiss"
    static let cachesOpenTrash = "unswap.caches.outcomeBanner.openTrash"
    static let cacheInspectorVerdict = "unswap.cacheInspector.verdict"
    static let cacheInspectorShowInFinder = "unswap.cacheInspector.showInFinder"
    static let cacheInspectorMoveToTrash = "unswap.cacheInspector.moveToTrash"
    static let cacheInspectorConfirmTrash = "unswap.cacheInspector.confirmTrash"
    static let cacheInspectorCancelTrash = "unswap.cacheInspector.cancelTrash"
    static let cacheInspectorOpenProcesses = "unswap.cacheInspector.openProcesses"

    static let historyOpenSettings = "unswap.history.openSettings"
    static let historyFilter = "unswap.history.filter"
    static let historyExport = "unswap.history.export"

    static let settingsCheckForUpdates = "unswap.settings.checkForUpdates"
    static let settingsUpdateCadence = "unswap.settings.updateCadence"
    static let settingsLaunchAtLogin = "unswap.settings.launchAtLogin"
    static let settingsIdleThreshold = "unswap.settings.idleThreshold"
    static let settingsAutoCleanToggle = "unswap.settings.autoCleanToggle"
    static let settingsMemoryAlertsToggle = "unswap.settings.memoryAlertsToggle"
    static let settingsMenuBarStyle = "unswap.settings.menuBarStyle"
    static let settingsExportDiagnostics = "unswap.settings.exportDiagnostics"
    static let settingsClearHistory = "unswap.settings.clearHistory"
    static let settingsResetSettings = "unswap.settings.resetSettings"

    static let onboardingSkip = "unswap.onboarding.skip"
    static let onboardingGetStarted = "unswap.onboarding.getStarted"
    static let onboardingIdleThreshold = "unswap.onboarding.idleThreshold"
    static let onboardingLaunchAtLogin = "unswap.onboarding.launchAtLogin"

    static func settingsProtect(for tool: ToolID) -> String { "unswap.settings.protect.\(tool.rawValue)" }
    static func settingsDetect(for tool: ToolID) -> String { "unswap.settings.detect.\(tool.rawValue)" }
}

import AppKit
import ObjectiveC
import SwiftUI
import UserNotifications

final class UnswapAppDelegate: NSObject, NSApplicationDelegate {
    var openMainWindow: (@MainActor () -> Void)?
    /// Opens the main window on a page; a clicked memory alert uses it.
    var showPage: (@MainActor (AppPage) -> Void)?
    var pendingPage: AppPage?
    var pendingOpenMainWindow = false
    private var explicitQuitRequested = false
    private var isSystemShuttingDown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.suppressStatusBarTilingConstraintUpdates()
        NSApp.setActivationPolicy(.accessory)
        UNUserNotificationCenter.current().delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handlePowerOff(_:)),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )
        let isLoginLaunch = launchedAsLoginItem
        if !isLoginLaunch {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let openMainWindow = self.openMainWindow {
                    openMainWindow()
                } else {
                    self.pendingOpenMainWindow = true
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindow?()
        }
        bringMainWindowToFront()
        return false
    }

    func quitExplicitly() {
        explicitQuitRequested = true
        NSApp.terminate(nil)
    }

    func handleQuitShortcut() {
        if BackgroundMode.current.keepsRunningOnQuitShortcut {
            closeVisibleAppWindows()
        } else {
            quitExplicitly()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if explicitQuitRequested || isSystemShuttingDown || isQuitAppleEvent() {
            return .terminateNow
        }
        if BackgroundMode.current.keepsRunningOnQuitShortcut {
            closeVisibleAppWindows()
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !BackgroundMode.current.keepsRunningAfterClosingWindow
    }

    @objc private func handlePowerOff(_ notification: Notification) {
        isSystemShuttingDown = true
    }

    @objc private func handleWindowWillClose(_ notification: Notification) {
        guard !BackgroundMode.current.keepsRunningAfterClosingWindow,
              !explicitQuitRequested,
              let closingWindow = notification.object as? NSWindow,
              isMainAppWindow(closingWindow) else {
            return
        }
        let hasOtherMain = NSApp.windows.contains {
            $0 !== closingWindow && $0.isVisible && isMainAppWindow($0)
        }
        if !hasOtherMain {
            quitExplicitly()
        }
    }

    private func bringMainWindowToFront() {
        for window in NSApp.windows where isMainAppWindow(window) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeVisibleAppWindows() {
        for window in NSApp.windows where window.isVisible && isMainAppWindow(window) {
            // Leave sheets (such as NSSavePanel export dialogs or onboarding) undisturbed.
            guard window.attachedSheet == nil else { continue }
            window.close()
        }
    }

    private var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == DescType(keyAELaunchedAsLogInItem)
    }

    private func isStatusBarWindow(_ window: NSWindow) -> Bool {
        NSStringFromClass(type(of: window)).contains("StatusBar")
    }

    private func isMainAppWindow(_ window: NSWindow) -> Bool {
        window.canBecomeMain
            && !(window is NSPanel)
            && !(window is NSSavePanel)
            && !(window is NSOpenPanel)
            && !isStatusBarWindow(window)
    }

    // Cmd+Q never gets here (the app menu routes it to handleQuitShortcut), so a quit Apple Event
    // comes from outside: logout, osascript, Activity Monitor, or an installer such as Homebrew.
    private func isQuitAppleEvent() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventClass == AEEventClass(kCoreEventClass)
            && event.eventID == AEEventID(kAEQuitApplication)
    }

    // Stops WindowServer Invalid window log spam on macOS 26+ when menu bar labels refresh while inactive.
    nonisolated private static func suppressStatusBarTilingConstraintUpdates() {
        guard #available(macOS 26.0, *) else { return }
        let selector = NSSelectorFromString("_needsTilingConstraintUpdate")
        guard let cls = NSClassFromString("NSStatusBarWindow"),
              let method = class_getInstanceMethod(cls, selector) else { return }
        let block: @convention(block) (AnyObject) -> Bool = { _ in false }
        let imp = imp_implementationWithBlock(block)
        if !class_addMethod(cls, selector, imp, method_getTypeEncoding(method)) {
            imp_removeBlock(imp)
        }
    }
}

/// Reports the visible height of the hosting window's screen so popovers size to the display they open on.
struct WindowScreenObserver: NSViewRepresentable {
    let onScreenHeightChange: (CGFloat?) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onScreenHeightChange = onScreenHeightChange
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onScreenHeightChange = onScreenHeightChange
        nsView.reportScreen()
    }

    final class ObserverView: NSView {
        var onScreenHeightChange: ((CGFloat?) -> Void)?
        private weak var observedWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if observedWindow !== window {
                if let observedWindow {
                    NotificationCenter.default.removeObserver(
                        self,
                        name: NSWindow.didChangeScreenNotification,
                        object: observedWindow
                    )
                }
                observedWindow = window
                if let window {
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(handleScreenChange(_:)),
                        name: NSWindow.didChangeScreenNotification,
                        object: window
                    )
                }
            }
            reportScreen()
        }

        @objc private func handleScreenChange(_ notification: Notification) {
            reportScreen()
        }

        func reportScreen() {
            guard let window else { return }
            let height = window.screen?.visibleFrame.height
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.onScreenHeightChange?(height)
            }
        }
    }
}

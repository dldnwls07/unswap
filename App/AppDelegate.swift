import AppKit
import ObjectiveC

final class UnswapAppDelegate: NSObject, NSApplicationDelegate {
    var openMainWindow: (@MainActor () -> Void)?
    private var explicitQuitRequested = false
    private var isSystemShuttingDown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.suppressStatusBarTilingConstraintUpdates()
        NSApp.setActivationPolicy(.accessory)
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
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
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
        if explicitQuitRequested || isSystemShuttingDown || isSystemQuitEvent() {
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
        for window in NSApp.windows where window.isVisible && !isStatusBarWindow(window) {
            if isMainAppWindow(window) || window is NSPanel {
                window.close()
            }
        }
    }

    private func isStatusBarWindow(_ window: NSWindow) -> Bool {
        NSStringFromClass(type(of: window)).contains("StatusBar")
    }

    private func isMainAppWindow(_ window: NSWindow) -> Bool {
        window.canBecomeMain && !(window is NSPanel) && !isStatusBarWindow(window)
    }

    private func isSystemQuitEvent() -> Bool {
        guard let reason = NSAppleEventManager.shared()
            .currentAppleEvent?
            .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?
            .typeCodeValue else {
            return false
        }
        let systemReasons: Set<OSType> = [
            OSType(kAEShutDown),
            OSType(kAERestart),
            OSType(kAELogOut)
        ]
        return systemReasons.contains(reason)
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

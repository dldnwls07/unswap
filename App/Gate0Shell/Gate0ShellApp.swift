import AppKit
import Darwin
import OSLog
import ServiceManagement
import SwiftUI

private let log = Logger(subsystem: "io.github.dldnwls07.unswap.gate0", category: "experiment")

@main
private enum Gate0EntryPoint {
    @MainActor
    static func main() {
        if Array(CommandLine.arguments.dropFirst()) == ["--check-probe"] {
            let passed = Gate0ShellApp.checkLibproc()
            print("libproc self probe: \(passed ? "passed" : "failed")")
            exit(passed ? EXIT_SUCCESS : EXIT_FAILURE)
        }
        Gate0ShellApp.main()
    }
}

struct Gate0ShellApp: App {
    @Environment(\.openWindow) private var openWindow
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"

    var body: some Scene {
        MenuBarExtra("Unswap Gate 0", systemImage: "gauge.with.dots.needle.50percent") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Build \(build)")
                Text("Login item: \(loginStatusLabel)")
                if let loginError {
                    Text(verbatim: loginError)
                        .foregroundStyle(.secondary)
                }
                Button("Register login item") { updateLoginItem(register: true) }
                    .disabled(loginStatus == .enabled || loginStatus == .requiresApproval)
                Button("Remove login item") { updateLoginItem(register: false) }
                    .disabled(loginStatus == .notRegistered || loginStatus == .notFound)
                Button("Refresh login status") { loginStatus = SMAppService.mainApp.status }
                Divider()
                Button("Open experiment window") {
                    openWindow(id: "experiment")
                    NSApp.activate()
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .padding()
            .onAppear {
                loginStatus = SMAppService.mainApp.status
                log.notice("panel appeared")
            }
            .onDisappear { log.notice("panel disappeared") }
        }
        .menuBarExtraStyle(.window)

        Window("Unswap Gate 0", id: "experiment") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Build \(build)")
                Text(Self.checkLibproc() ? "libproc probe passed" : "libproc probe failed")
            }
            .padding(24)
            .onAppear { log.notice("experiment window appeared") }
        }
        .defaultLaunchBehavior(.suppressed)
    }

    init() {
        let clock = ContinuousClock()
        let awakeClock = SuspendingClock()
        var previous = clock.now
        var previousAwake = awakeClock.now
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                let now = clock.now
                let nowAwake = awakeClock.now
                let elapsed = Self.seconds(previous.duration(to: now))
                let awake = Self.seconds(previousAwake.duration(to: nowAwake))
                previous = now
                previousAwake = nowAwake
                log.notice(
                    "timer interval_seconds=\(elapsed, privacy: .public) awake_seconds=\(awake, privacy: .public)"
                )
            }
        }
        let buildNumber = build
        log.notice("started build=\(buildNumber, privacy: .public) pid=\(getpid(), privacy: .public)")
    }

    private static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    private var loginStatusLabel: String {
        switch loginStatus {
        case .notRegistered: String(localized: "Not registered")
        case .enabled: String(localized: "Enabled")
        case .requiresApproval: String(localized: "Requires approval")
        case .notFound: String(localized: "Not found")
        @unknown default: String(localized: "Unknown")
        }
    }

    private func updateLoginItem(register: Bool) {
        loginError = nil
        defer { loginStatus = SMAppService.mainApp.status }
        do {
            if register {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
    }

    fileprivate static func checkLibproc() -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return getuid() != 0
            && proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, size) == size
            && info.pbi_uid == getuid()
            && info.pbi_start_tvsec > 0
    }
}

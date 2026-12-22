import Testing
@testable import UnswapCore

struct LaunchMemoryTests {
    private func process(
        _ pid: PID, _ path: String, _ arguments: [String] = [], parent: PID, start: UInt64 = 1
    ) -> ProcessSnapshot {
        ProcessSnapshot(
            id: ProcessIdentity(pid: pid, startMicros: start), parentPID: parent, executablePath: path,
            arguments: arguments, cpuTime: .zero, diskIOBytes: 0, physFootprint: 0,
            listeningPorts: [], establishedConnections: 0)
    }

    private func claude(_ pid: PID = 100) -> ProcessSnapshot { process(pid, "/opt/homebrew/bin/claude", parent: 50) }

    private func server(parent: PID, start: UInt64 = 1) -> ProcessSnapshot {
        process(200, "/opt/homebrew/bin/node", ["node", "/opt/homebrew/bin/npx", "-y", "@playwright/mcp"],
                parent: parent, start: start)
    }

    /// Evaluates each scan 30 s after the previous one; returns what the last one said about `pid`.
    private func leftBehind(_ pid: PID = 200, after scans: [[ProcessSnapshot]], resetBeforeLast: Bool = false)
        -> LeftBehind? {
        var engine = Engine()
        for (index, scan) in scans.enumerated() {
            if resetBeforeLast, index == scans.count - 1 { engine.resetActivity() }
            _ = engine.evaluate(scan, at: reading(Double(index * 30)), settings: CoreSettings())
        }
        return engine.latestLeftBehind.first { $0.key.pid == pid }?.value
    }

    @Test func namesTheAppOnceItIsGoneAndKeepsTheFirstTime() {
        #expect(leftBehind(after: [[claude(), server(parent: 100)]]) == nil)
        let gone = LeftBehind(launcher: "claude", sinceWall: reading(30).wall)
        #expect(leftBehind(after: [[claude(), server(parent: 100)], [server(parent: 1)]]) == gone)
        #expect(leftBehind(after: [[claude(), server(parent: 100)], [server(parent: 1)], [server(parent: 1)]]) == gone)
    }

    @Test func wrappersLeftUnderLaunchdStillCount() {
        // claude → uv → python: uv survives and hides that the app is gone.
        let python = process(200, "/usr/bin/python3.12", ["python3", "-m", "browser_use"], parent: 150)
        let uvRun = { process(150, "/opt/homebrew/bin/uv", parent: $0) }
        #expect(leftBehind(after: [[claude(), uvRun(100), python], [uvRun(1), python]])?.launcher == "claude")
    }

    @Test func claimsNothingItDidNotSee() {
        // Started by launchd, or orphaned before the first scan.
        #expect(leftBehind(after: [[server(parent: 1)], [server(parent: 1)]]) == nil)
        // Same PID, different process.
        #expect(leftBehind(after: [[claude(), server(parent: 100)], [server(parent: 1, start: 2)]]) == nil)
        // Only a shell was seen.
        let shell = process(100, "/bin/zsh", parent: 1)
        #expect(leftBehind(after: [[shell, server(parent: 100)], [server(parent: 1)]]) == nil)
        // A bare runtime names nobody.
        let java = process(100, "/usr/bin/java", parent: 50)
        #expect(leftBehind(after: [[java, server(parent: 100)], [server(parent: 1)]]) == nil)
    }

    @Test func detachedWhileTheAppStillRunsIsNotLeftBehind() {
        #expect(leftBehind(after: [[claude(), server(parent: 100)], [claude(), server(parent: 1)]]) == nil)
    }

    @Test func aReloadedWindowStillLeavesItsServerBehind() {
        // Cursor keeps running, but the extension host that started the server is gone: that is the leak to name.
        let main = process(90, "/Applications/Cursor.app/Contents/MacOS/Cursor", parent: 1)
        let host = process(
            100, "/Applications/Cursor.app/Contents/Frameworks/Cursor Helper (Plugin)", parent: 90)
        #expect(leftBehind(after: [[main, host, server(parent: 100)], [main, server(parent: 1)]])?.launcher == "Cursor")
    }

    @Test func survivesAPause() {
        let scans = [[claude(), server(parent: 100)], [server(parent: 1)]]
        #expect(leftBehind(after: scans, resetBeforeLast: true)?.launcher == "claude")
    }

    @Test func neverChangesTheVerdict() {
        var seen = Engine()
        var unseen = Engine()
        _ = seen.evaluate([claude(), server(parent: 100)], at: reading(0), settings: CoreSettings())
        _ = unseen.evaluate([server(parent: 1)], at: reading(0), settings: CoreSettings())
        for minute in 1...61 {
            let now = reading(Double(minute * 60))
            let orphan = [server(parent: 1)]
            #expect(seen.evaluate(orphan, at: now, settings: CoreSettings())
                == unseen.evaluate(orphan, at: now, settings: CoreSettings()))
        }
        #expect(seen.latestLeftBehind.count == 1)
        #expect(seen.manualCandidates == unseen.manualCandidates)
    }

    @Test func launcherNamesDropHelpersAndVersionFolders() {
        let name = { ProcessDescriptor.launcherName(self.process(1, $0, parent: 1)) }
        #expect(name("/Applications/Cursor.app/Contents/Frameworks/Cursor Helper (Plugin)") == "Cursor")
        #expect(name("/Users/dev/.local/share/claude/versions/2.1.354") == "claude")
        #expect(name("/opt/homebrew/bin/claude") == "claude")
    }
}

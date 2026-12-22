/// Which app left a process behind. Only the launching process is known to be gone: another window or session
/// of the app may still run (reloading an editor window leaks servers too).
/// Display only: no verdict or cleanup path reads it.
public struct LeftBehind: Hashable, Sendable {
    public let launcher: String
    /// Wall time (since the Unix epoch) of the first scan that found the launcher gone.
    public let sinceWall: Duration

    public init(launcher: String, sinceWall: Duration) {
        self.launcher = launcher
        self.sinceWall = sinceWall
    }
}

/// Remembers the app behind each process while it runs. macOS forgets it: once the launcher exits, the parent
/// becomes launchd. Kept in memory only, so it knows nothing about launchers that exited before Unswap started.
struct LaunchMemory: Sendable {
    private struct Entry: Sendable {
        let launcher: String
        let launcherID: ProcessIdentity
        var leftAt: Duration?
    }

    /// Runtimes and build tools launch processes too, but naming them as the culprit tells the user nothing.
    private static let unnamedLaunchers: Set<String> = ["bun", "deno", "gradle", "java", "node", "ruby"]

    private var entries: [ProcessIdentity: Entry] = [:]

    /// Call once per scan and process. Returns a value only when the launcher was seen alive before and is gone now.
    mutating func observe(_ process: ProcessSnapshot, in tree: ProcessTree, atWall wall: Duration) -> LeftBehind? {
        let chain = ProcessDescriptor.launchChain(of: process, in: tree)
        if let app = chain.app {
            let name = ProcessDescriptor.launcherName(app)
            let lower = name.lowercased()
            let isNamed = !Self.unnamedLaunchers.contains(lower) && !lower.hasPrefix("python")
            entries[process.id] = isNamed ? Entry(launcher: name, launcherID: app.id) : nil
            return nil
        }
        guard chain.reachedLaunchd, var entry = entries[process.id],
              // A daemon may detach on purpose while its app keeps running: that is not left behind.
              tree.processes[entry.launcherID.pid]?.id != entry.launcherID else { return nil }
        let since = entry.leftAt ?? wall
        entry.leftAt = since
        entries[process.id] = entry
        return LeftBehind(launcher: entry.launcher, sinceWall: since)
    }

    mutating func prune(keeping alive: Set<ProcessIdentity>) {
        entries = entries.filter { alive.contains($0.key) }
    }
}

/// A tool that writes to a cache root while it runs. Cleanup of that root is refused while the tool is
/// running, and also when Unswap cannot tell (fail closed).
public enum CacheOwner: String, Hashable, Sendable, CaseIterable, Codable {
    case gradle
    case xcode
    case homebrew
    case npm
    case yarn

    public var displayName: String {
        switch self {
        case .gradle: "Gradle"
        case .xcode: "Xcode"
        case .homebrew: "Homebrew"
        case .npm: "npm"
        case .yarn: "Yarn"
        }
    }

    /// Executable names (lowercased) whose processes may belong to this owner.
    public var executableNames: Set<String> {
        switch self {
        case .gradle: ["java"]
        case .xcode: ["xcode", "xcodebuild", "xcbbuildservice", "swbbuildservice"]
        case .homebrew: ["ruby"]
        case .npm, .yarn: ["node"]
        }
    }

    /// Substrings of argv that identify the owner. Empty means the executable name alone is enough.
    public var argumentMarkers: [String] {
        switch self {
        case .gradle: DevToolCacheCatalog.gradleProcessMarkers
        case .xcode: []
        // `brew` is a shell script that execs Homebrew's ruby with `Library/Homebrew/brew.rb`.
        case .homebrew: ["/Homebrew/brew.rb"]
        case .npm: ["npm-cli.js", "npx-cli.js"]
        case .yarn: ["yarn.js", "/yarn/bin/yarn"]
        }
    }

    /// Owner state from one process snapshot. Argv is read only for `executableNames`.
    /// A candidate process whose argv could not be read may be the owner, so the answer is unknown.
    public func state(from snapshots: [ProcessSnapshot]?) -> OwnerPresence {
        if self == .gradle { return DevToolCacheCatalog.gradleOwnerState(from: snapshots) }
        guard let snapshots else { return .unknown("process list unavailable") }
        var unreadable: ProcessSnapshot?
        for snapshot in snapshots where executableNames.contains(snapshot.executableName.lowercased()) {
            if argumentMarkers.isEmpty {
                return .present("pid \(snapshot.id.pid) (\(snapshot.executableName))")
            }
            if snapshot.argumentsUnreadable {
                unreadable = unreadable ?? snapshot
                continue
            }
            if let marker = matchedMarker(snapshot, among: snapshots) {
                return .present("pid \(snapshot.id.pid) (\(marker))")
            }
        }
        if let unreadable {
            return .unknown("arguments unreadable for pid \(unreadable.id.pid)")
        }
        return .absent
    }

    private func matchedMarker(_ snapshot: ProcessSnapshot, among snapshots: [ProcessSnapshot]) -> String? {
        if let marker = argumentMarkers.first(where: { marker in
            snapshot.arguments.contains { $0.contains(marker) }
        }) {
            return marker
        }
        // `npm i -g yarn` and corepack run `node <prefix>/bin/yarn`, hiding the real script behind a symlink.
        if let script = ProcessDescriptor.firstScriptToken(in: snapshot.arguments)?
            .split(separator: "/").last.map(String.init),
           scriptNames.contains(script) {
            return script
        }
        guard self == .npm, let title = snapshot.arguments.first,
              ["npm", "npx"].contains(title) || title.hasPrefix("npm ") || title.hasPrefix("npx ") else { return nil }
        // npm rewrites its process title ("npm exec @scope/pkg"), hiding npm-cli.js. An `npm exec` / `npx`
        // wrapper that already launched the package (a child other than a shell or git) has finished
        // installing and only waits; install scripts and git fetches still count as npm at work.
        let isExecWrapper = title.hasPrefix("npm exec") || title == "npx" || title.hasPrefix("npx ")
        let launchedPackage = snapshots.contains {
            $0.parentPID == snapshot.id.pid && !Self.installHelperNames.contains($0.executableName.lowercased())
        }
        guard !(isExecWrapper && launchedPackage) else { return nil }
        return Self.safeNpmMarker(from: title)
    }

    private static let npmSubcommands: Set<String> = [
        "add", "audit", "ci", "dedupe", "exec", "fund", "i", "install", "link",
        "outdated", "prune", "rebuild", "remove", "run", "test", "uninstall", "update"
    ]

    /// Never echoes URLs, tokens, paths or package specs from rewritten `npm`/`npx` titles.
    private static func safeNpmMarker(from title: String) -> String {
        if title == "npx" || title.hasPrefix("npx ") { return "npx" }
        if title.hasPrefix("npm ") {
            let sub = title.split(separator: " ").dropFirst().first.map(String.init)
            if let sub, npmSubcommands.contains(sub) { return "npm \(sub)" }
        }
        return "npm"
    }

    private var scriptNames: Set<String> {
        switch self {
        case .npm: ["npm", "npx"]
        case .yarn: ["yarn", "yarnpkg"]
        case .gradle, .xcode, .homebrew: []
        }
    }

    /// Children that mean npm is still installing: shells run install scripts, git and ssh fetch git deps.
    private static let installHelperNames: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "git", "ssh"]

    /// Default for callers that did not wire a live probe: refuse instead of assuming the tool is gone.
    public static let unverifiedProbe: @Sendable (CacheOwner) async -> OwnerPresence = { owner in
        .unknown("\(owner.displayName) status not checked")
    }
}

public extension DevToolCacheCatalog {
    /// The Kotlin daemon loads compiler jars from `~/.gradle/caches` on demand, so it blocks cleanup too.
    static let gradleProcessMarkers: [String] = [
        "GradleDaemon",
        "KotlinCompileDaemon",
        "GradleWrapperMain",
        "GradleWorkerMain",
        "org.gradle.launcher.GradleMain"
    ]

    static func gradleOwnerState(from snapshots: [ProcessSnapshot]?) -> OwnerPresence {
        guard let snapshots else { return .unknown("process list unavailable") }
        for snapshot in snapshots {
            if let marker = gradleProcessMarkers.first(where: { marker in
                snapshot.executablePath.contains(marker)
                    || snapshot.arguments.contains { $0.contains(marker) }
            }) {
                return .present("pid \(snapshot.id.pid) (\(marker))")
            }
        }
        // A java process whose argv could not be read may be a Gradle daemon; unknown refuses cleanup.
        if let unread = snapshots.first(where: {
            $0.argumentsUnreadable && $0.executableName.lowercased() == "java"
        }) {
            return .unknown("arguments unreadable for pid \(unread.id.pid)")
        }
        return .absent
    }
}

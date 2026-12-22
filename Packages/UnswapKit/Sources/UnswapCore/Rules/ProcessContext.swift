import Foundation

public struct ProcessDescriptor: Hashable, Sendable {
    public let detail: String?
    public let projectName: String?
    public let parentName: String?
    public let commandSummary: String?

    public init(
        detail: String? = nil,
        projectName: String? = nil,
        parentName: String? = nil,
        commandSummary: String? = nil
    ) {
        self.detail = detail
        self.projectName = projectName
        self.parentName = parentName
        self.commandSummary = commandSummary
    }

    private static let genericFolders: Set<String> = [
        "app", "bin", "build", "dist", "lib", "out", "src", "target"
    ]
    private static let genericScriptStems: Set<String> = [
        "app", "cli", "entry", "index", "launch", "main", "mcp", "mcp-entry", "mcp-server",
        "mcp_entry", "mcp_server", "server", "server.bundle", "worker"
    ]
    private static let scriptWrapperFolders: Set<String> = [
        ".", "..", ".bin", "mcp", "node_modules", "packages", "scripts", "sidecar", "sidecars"
    ]
    private static let runtimeNames: Set<String> = [
        "node", "nodejs", "npm", "npx", "python", "uvx"
    ]
    private static let wrapperNames: Set<String> = [
        "bash", "bunx", "env", "fish", "npm", "npx", "pnpm", "sh", "uv", "uvx", "yarn", "zsh"
    ]

    public static func describe(
        _ process: ProcessSnapshot,
        in tree: ProcessTree,
        match: ToolMatch
    ) -> ProcessDescriptor {
        ProcessDescriptor(
            detail: match.detail ?? extractScriptDetail(for: match.tool, process: process),
            projectName: projectName(from: process.workingDirectory),
            parentName: parentName(for: process, in: tree),
            commandSummary: commandSummary(for: process)
        )
    }

    public static func extractMCPDetail(from process: ProcessSnapshot) -> String? {
        if let launched = MCPRule.launchedPackage(process.arguments) {
            guard launched.lowercased().contains("mcp") else { return nil }
            return packageName(from: launched) ?? projectName(from: process.workingDirectory) ?? "mcp"
        }

        if let firstTitle = safeProcessTitle(process.arguments.first),
           firstTitle.lowercased().contains("mcp") {
            return firstTitle
        }

        let script = firstScriptToken(in: process.arguments)
        let pkg = script.flatMap(extractNodePackage)
        let hasMCP = (script?.lowercased().contains("mcp") ?? false)
            || (pkg?.lowercased().contains("mcp") ?? false)
        guard hasMCP else { return nil }

        if let pkg, pkg.lowercased().contains("mcp") { return pkg }
        if let mode = flagValue(named: ["--mode", "--server", "--name"], in: process.arguments) { return mode }
        if let stem = script.flatMap(specificScriptStem) { return stem }
        if let folder = script.flatMap(scriptFolderName) { return folder }
        if let project = projectName(from: process.workingDirectory) { return project }
        return script.flatMap(basename)
    }

    public static func extractScriptDetail(for tool: ToolID, process: ProcessSnapshot) -> String? {
        switch tool {
        case .node:
            return extractNodeDetail(arguments: process.arguments, workingDirectory: process.workingDirectory)
        case .python:
            return extractPythonDetail(arguments: process.arguments)
        case .mcp:
            return extractMCPDetail(from: process)
        default:
            return nil
        }
    }

    public static func projectName(from workingDirectory: String?) -> String? {
        guard let workingDirectory, !workingDirectory.isEmpty, workingDirectory != "~" else { return nil }
        let parts = workingDirectory.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty else { return nil }

        let minIndex: Int
        if parts.first == "Users" {
            guard parts.count > 2 else { return nil }
            minIndex = 2
        } else if parts.first == "~" {
            guard parts.count > 1 else { return nil }
            minIndex = 1
        } else {
            minIndex = 0
        }

        for index in stride(from: parts.count - 1, through: minIndex, by: -1) {
            let segment = parts[index]
            if genericFolders.contains(segment.lowercased()) || isVersionSegment(segment) {
                continue
            }
            return segment
        }
        return nil
    }

    private static func scriptFolderName(from scriptPath: String) -> String? {
        let components = scriptPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard components.count > 1 else { return nil }
        let directories = components.dropLast()
        let minIndex: Int
        if directories.first == "Users" {
            guard directories.count > 2 else { return nil }
            minIndex = 2
        } else if directories.first == "~" {
            guard directories.count > 1 else { return nil }
            minIndex = 1
        } else {
            minIndex = 0
        }

        for index in stride(from: directories.count - 1, through: minIndex, by: -1) {
            let segment = directories[index]
            let lower = segment.lowercased()
            if genericFolders.contains(lower) || scriptWrapperFolders.contains(lower) || isVersionSegment(segment) {
                continue
            }
            return segment
        }
        return nil
    }

    private static func commandSummary(for process: ProcessSnapshot) -> String? {
        guard let command = process.arguments.first, !process.executableName.isEmpty else { return nil }
        // Both the command title and arguments may carry credentials or inline source code.
        let hasHiddenArguments = process.arguments.count > 1 || basename(command) != process.executableName
        return hasHiddenArguments ? "\(process.executableName) …" : process.executableName
    }

    private static func extractNodeDetail(arguments: [String], workingDirectory: String?) -> String? {
        if let launched = MCPRule.launchedPackage(arguments) {
            return packageName(from: launched) ?? projectName(from: workingDirectory)
        }
        if let firstTitle = safeProcessTitle(arguments.first) { return firstTitle }

        let script = firstScriptToken(in: arguments)
        if let pkg = script.flatMap(extractNodePackage) { return pkg }
        if let mode = flagValue(named: ["--mode", "--name"], in: arguments) { return mode }
        if let stem = script.flatMap(specificScriptStem) { return stem }
        if let project = projectName(from: workingDirectory) { return project }
        return script.flatMap(basename)
    }

    private static func extractPythonDetail(arguments: [String]) -> String? {
        var index = 1
        while index < arguments.count {
            let token = arguments[index]
            if token == "-" { return nil } // The script comes from stdin; what follows are its arguments.
            if token == "-W" || token == "-X" || token == "--check-hash-based-pycs" {
                index += 2
                continue
            }
            // Short flags cluster (`-Ic`, `-mtool`); -W and -X take the rest of the token as their value.
            if token.hasPrefix("-"), !["--", "-W", "-X"].contains(where: token.hasPrefix),
               let flag = token.firstIndex(where: { $0 == "c" || $0 == "m" }) {
                if token[flag] == "c" { return "-c" }
                let module = String(token[token.index(after: flag)...])
                return module.isEmpty ? arguments.dropFirst(index + 1).first : module
            }
            if !token.isEmpty, !token.hasPrefix("-") {
                return basename(token)
            }
            index += 1
        }
        return nil
    }

    private static func firstScriptToken(in arguments: [String]) -> String? {
        for token in arguments.dropFirst() {
            if token == "-" { return nil } // Read from stdin; what follows are the script's arguments.
            // `node -e <source>` has no script: the next token is inline code and may carry secrets.
            // Short flags cluster (`-pe`); Node has no other short flag spelled with e or p.
            let isShortCluster = token.hasPrefix("-") && !token.hasPrefix("--")
            if (isShortCluster && token.dropFirst().contains { $0 == "e" || $0 == "p" })
                || ["--eval", "--print"].contains(token)
                || token.hasPrefix("--eval=") || token.hasPrefix("--print=") {
                return nil
            }
            if !token.isEmpty, !token.hasPrefix("-") { return token }
        }
        return nil
    }

    private static func extractNodePackage(from path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let nmIndex = parts.lastIndex(of: "node_modules"), nmIndex + 1 < parts.count else {
            return nil
        }
        let first = parts[nmIndex + 1]
        if first == ".bin", nmIndex + 2 < parts.count {
            return parts[nmIndex + 2]
        }
        if first.hasPrefix("@"), nmIndex + 2 < parts.count {
            return "\(first)/\(parts[nmIndex + 2])"
        }
        return first.hasPrefix(".") ? nil : first
    }

    private static func flagValue(named names: [String], in arguments: [String]) -> String? {
        for index in arguments.indices {
            let token = arguments[index]
            for name in names {
                if token.hasPrefix(name + "=") {
                    let value = String(token.dropFirst(name.count + 1))
                    if let name = safeOptionValue(value) { return name }
                } else if token == name, index + 1 < arguments.count {
                    let value = arguments[index + 1]
                    if let name = safeOptionValue(value) { return name }
                }
            }
        }
        return nil
    }

    private static func specificScriptStem(_ path: String) -> String? {
        guard let file = basename(path) else { return nil }
        let stem = stripScriptExtension(file)
        return genericScriptStems.contains(stem.lowercased()) ? nil : stem
    }

    private static func stripScriptExtension(_ filename: String) -> String {
        for ext in [".mjs", ".cjs", ".js", ".ts", ".py"] where filename.lowercased().hasSuffix(ext) {
            return String(filename.dropLast(ext.count))
        }
        return filename
    }

    private static func basename(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        return path.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init)
    }

    private static func isVersionSegment(_ segment: String) -> Bool {
        let stripped = segment.hasPrefix("v") ? String(segment.dropFirst()) : segment
        guard let first = stripped.first, first.isNumber, stripped.contains(".") else { return false }
        return stripped.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) || $0 == "." || $0 == "-" }
    }
}

// MARK: - Launching app

extension ProcessDescriptor {
    public static func parentName(for process: ProcessSnapshot, in tree: ProcessTree) -> String? {
        launchChain(of: process, in: tree).name
    }

    struct LaunchChain {
        /// What to call the parent; may be a wrapper such as `npx` when nothing better is known.
        var name: String?
        /// The first ancestor that is not a wrapper, when there is one.
        var app: ProcessSnapshot?
        /// launchd was reached through wrappers only: whatever launched this process is gone.
        var reachedLaunchd = false
    }

    static func launchChain(of process: ProcessSnapshot, in tree: ProcessTree) -> LaunchChain {
        var currentPID = process.parentPID
        var visited: Set<PID> = [process.id.pid]
        var chain = LaunchChain()

        for _ in 0..<6 {
            if currentPID == 1 {
                chain.reachedLaunchd = true
                break
            }
            guard currentPID > 1,
                  visited.insert(currentPID).inserted,
                  let parent = tree.processes[currentPID] else {
                break
            }
            let name = launcherName(parent)
            let lower = name.lowercased()
            let isWrapper = wrapperNames.contains(lower)
                || (lower == "node" && MCPRule.launchedPackage(parent.arguments) != nil)
            if !isWrapper {
                chain.name = name
                chain.app = parent
                break
            }
            if chain.name == nil || parent.parentPID <= 1 { chain.name = name }
            currentPID = parent.parentPID
        }
        return chain
    }

    /// The app's name rather than its helper's or version folder's:
    /// `Cursor Helper (Plugin)` → `Cursor`, `…/claude/versions/2.1.0` → `claude`.
    static func launcherName(_ process: ProcessSnapshot) -> String {
        // A Kotlin daemon's parent is a Gradle daemon; "java" told the user nothing.
        if process.arguments.contains(GradleRule.mainClass) { return "Gradle" }
        let name = process.executableName
        if let helper = name.range(of: " Helper"), helper.lowerBound > name.startIndex {
            return String(name[..<helper.lowerBound])
        }
        let parts = process.executablePath.split(separator: "/").map(String.init)
        if isVersionSegment(name), parts.count > 2, parts[parts.count - 2] == "versions" {
            return parts[parts.count - 3]
        }
        return name
    }
}

private extension ProcessDescriptor {
    static let secretTitlePrefixes: [String] = [
        "sk-", "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "AKIA", "xox"
    ]

    static func isRuntime(_ name: String) -> Bool {
        let lower = name.lowercased()
        return runtimeNames.contains(lower) || lower.hasPrefix("python")
    }

    /// What to call the package `npx` or `uvx` was given. A URL or path can hold a token or a home folder, so only a
    /// plain package name is kept as it is; anything else is cut down to one path component, or nil.
    static func packageName(from argument: String) -> String? {
        if !secretTitlePrefixes.contains(where: { argument.hasPrefix($0) }),
           argument.wholeMatch(of: /(@[\w.\-]+\/)?[\w.\-]+(\[[\w,\-]+\])?((@|==)[\w.\-^~*+]+)?/) != nil {
            return argument
        }
        // The query and fragment go first: they can contain slashes.
        guard let location = argument.split(whereSeparator: { "?#".contains($0) }).first else { return nil }
        let isURL = location.contains("://")
        var parts = location.split(separator: "/")
        // Drop the scheme and the host with its credentials. A later component may still be a token, so only one
        // that says what it is counts.
        if isURL { parts = parts.dropFirst(2).filter { $0.lowercased().contains("mcp") } }
        // `/Users/<name>` alone is a home folder.
        guard isURL || (parts.count > 1 && !(parts.count == 2 && parts[0] == "Users")),
              let name = parts.last?.split(whereSeparator: { "@:".contains($0) }).first else { return nil }
        return safeProcessTitle(name.hasSuffix(".git") ? String(name.dropLast(4)) : String(name))
    }

    /// The value of an option such as `--server`, unless it is a URL or looks like a secret.
    static func safeOptionValue(_ value: String) -> String? {
        value.contains("://") || value.contains("@") ? nil : safeProcessTitle(value)
    }

    static func safeProcessTitle(_ argument: String?) -> String? {
        guard let title = basename(argument), !isRuntime(title) else { return nil }
        guard !title.hasPrefix("-"),
              title.count <= 64,
              !title.contains("="),
              !title.contains("://"),
              !secretTitlePrefixes.contains(where: { title.hasPrefix($0) }),
              title.unicodeScalars.allSatisfy({ scalar in
                  let value = scalar.value
                  return (48...57).contains(value)
                      || (65...90).contains(value)
                      || (97...122).contains(value)
                      || value == 45 || value == 95 || value == 46 || value == 64
              }) else {
            return nil
        }
        return title
    }
}

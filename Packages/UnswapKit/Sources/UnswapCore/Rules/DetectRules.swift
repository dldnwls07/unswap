// Detect-only rules: they explain a process. Only an orphaned MCP server is offered for manual cleanup.

/// Data-only detect rule: executable name/prefix + required argv substrings.
public struct SignatureRule: ToolRule {
    public let id: ToolID
    public let executableNames: Set<String>
    public let executablePrefixes: [String]
    /// Every entry must appear as a substring of some argument.
    public let argvContains: [String]

    public init(id: ToolID, executableNames: Set<String> = [], executablePrefixes: [String] = [],
                argvContains: [String] = []) {
        self.id = id
        self.executableNames = executableNames
        self.executablePrefixes = executablePrefixes
        self.argvContains = argvContains
    }

    public var support: ToolSupport { .detectOnly }

    public func identify(_ process: ProcessSnapshot, in tree: ProcessTree) -> ToolMatch? {
        let argvMatches = argvContains.allSatisfy { needle in process.arguments.contains { $0.contains(needle) } }
        guard argvMatches else { return nil }
        return ToolMatch(
            tool: id,
            role: process.listeningPorts.isEmpty ? nil : .server,
            detail: ProcessDescriptor.extractScriptDetail(for: id, process: process)
        )
    }

    public static let node = SignatureRule(id: .node, executableNames: ["node"])
    public static let python = SignatureRule(id: .python, executablePrefixes: ["python"])
}

/// MCP servers launched through `npx`, `npm exec`, `uvx` or direct `node` MCP entrypoints.
public struct MCPRule: ToolRule {
    public init() {}
    public var id: ToolID { .mcp }
    public var support: ToolSupport { .detectOnly }
    public var executableNames: Set<String> { ["node", "npm", "npx", "uvx"] }

    public func identify(_ process: ProcessSnapshot, in tree: ProcessTree) -> ToolMatch? {
        guard let detail = ProcessDescriptor.extractMCPDetail(from: process) else { return nil }
        return ToolMatch(tool: id, role: .server, detail: detail)
    }

    /// An orphan (its AI app exited, reparented to launchd) has no client left on its stdio. A LISTEN port or
    /// inbound connection could still mean HTTP clients. Other MCP servers get no evidence: they stay detect-only.
    public func evidence(for process: ProcessSnapshot, ctx: RuleContext) -> [Evidence] {
        guard process.parentPID == 1 else { return [] }
        return [
            Evidence(.orphaned, pointsToIdle: true),
            Evidence(.listeningServer, pointsToIdle: process.listeningPorts.isEmpty,
                     value: Double(process.listeningPorts.count)),
            Evidence(.clientConnections, pointsToIdle: !process.socketsUnreadable && process.inboundConnections == 0,
                     value: Double(process.inboundConnections))
        ]
    }

    /// Only an orphan may be cleaned, by hand. Its evidence must be quiet, and so must everything it launched
    /// (`ProcessTree.launchedProcessesAreQuiet`, checked by Engine and again before SIGTERM).
    public func manualCleanupPlan(for process: ProcessSnapshot, match: ToolMatch) -> CleanupPlan? {
        process.parentPID == 1 ? .terminate(grace: .seconds(5), order: 2) : nil
    }

    /// First non-flag token after the launcher. npm may rewrite argv to one "npm exec pkg" title.
    static func launchedPackage(_ argv: [String]) -> String? {
        let tokens = argv.flatMap { $0.split(separator: " ").map(String.init) }
        guard let launcher = tokens.indices.first(where: { idx in
            let name = tokens[idx].split(separator: "/").last.map(String.init) ?? tokens[idx]
            return ["npx", "npx-cli.js", "uvx"].contains(name)
                || (name == "exec" && idx > 0 && ["npm", "npm-cli.js"].contains { tokens[idx - 1].hasSuffix($0) })
        }) else { return nil }
        return tokens[(launcher + 1)...].first { !$0.hasPrefix("-") }
    }
}

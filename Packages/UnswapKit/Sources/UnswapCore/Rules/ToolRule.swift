// Rules only judge: they return matches, evidence and plans, never act.

public enum ToolSupport: Hashable, Sendable {
    case cleanup(supportedMajors: Set<Int>)
    case detectOnly

    /// True only for a cleanup rule and an extractable, supported major version.
    public func allowsCleanup(version: String?) -> Bool {
        guard case .cleanup(let majors) = self,
              let major = version?.split(separator: ".").first.flatMap({ Int($0) })
        else { return false }
        return majors.contains(major)
    }
}

public enum ToolRole: String, Hashable, Sendable, Codable {
    case daemon, server
}

public struct ToolMatch: Hashable, Sendable {
    public let tool: ToolID
    public let version: String?
    public let role: ToolRole?
    /// Tool-specific identifier, e.g. the MCP package name. Data, not prose.
    public let detail: String?

    public init(tool: ToolID, version: String? = nil, role: ToolRole? = nil, detail: String? = nil) {
        self.tool = tool
        self.version = version
        self.role = role
        self.detail = detail
    }
}

public enum CleanupPlan: Hashable, Sendable {
    /// SIGTERM, wait `grace`, then escalate. Lower `order` is terminated first.
    case terminate(grace: Duration, order: Int)
}

public struct RuleContext: Sendable {
    public let tree: ProcessTree
    /// Tools with at least one active process in this scan.
    public let activeTools: Set<ToolID>

    public init(tree: ProcessTree, activeTools: Set<ToolID> = []) {
        self.tree = tree
        self.activeTools = activeTools
    }
}

public protocol ToolRule: Sendable {
    var id: ToolID { get }
    var support: ToolSupport { get }
    /// Exact executable names (lowercased), the RuleRegistry index.
    var executableNames: Set<String> { get }
    /// Lowercased executable-name prefixes, for families like python3.12.
    var executablePrefixes: [String] { get }
    func identify(_ process: ProcessSnapshot, in tree: ProcessTree) -> ToolMatch?
    func evidence(for process: ProcessSnapshot, ctx: RuleContext) -> [Evidence]
    func cleanupPlan(for match: ToolMatch) -> CleanupPlan?
}

extension ToolRule {
    public var executablePrefixes: [String] { [] }
    public func evidence(for process: ProcessSnapshot, ctx: RuleContext) -> [Evidence] { [] }
    public func cleanupPlan(for match: ToolMatch) -> CleanupPlan? { nil }
}

public struct ProcessTree: Sendable {
    public let processes: [PID: ProcessSnapshot]
    private let childPIDs: [PID: [PID]]

    public init(_ snapshots: [ProcessSnapshot]) {
        processes = Dictionary(snapshots.map { ($0.id.pid, $0) }, uniquingKeysWith: { first, _ in first })
        childPIDs = Dictionary(grouping: snapshots, by: \.parentPID).mapValues { $0.map(\.id.pid) }
    }

    public func children(of pid: PID) -> [ProcessSnapshot] {
        (childPIDs[pid] ?? []).compactMap { processes[$0] }
    }
}

/// Rules indexed by executable name; first rule (registration order) to identify wins.
public struct RuleRegistry: Sendable {
    public let rules: [any ToolRule]
    private let byName: [String: [Int]]

    public init(_ rules: [any ToolRule]) {
        self.rules = rules
        var index: [String: [Int]] = [:]
        for (position, rule) in rules.enumerated() {
            for name in rule.executableNames { index[name, default: []].append(position) }
        }
        byName = index
    }

    /// MCP before Node so `npx …-mcp` is not reported as a plain Node process.
    public static let standard = RuleRegistry([
        GradleRule(), KotlinDaemonRule(), MCPRule(), SignatureRule.node, SignatureRule.python
    ])

    /// Names to pass as `ProcessSource.snapshot(argvFor:)`.
    public var argvExecutableNames: Set<String> { Set(byName.keys) }

    public func rules(forExecutable name: String) -> [any ToolRule] {
        let lower = name.lowercased()
        let indices = Set(byName[lower] ?? [])
            .union(rules.indices.filter { position in
                rules[position].executablePrefixes.contains { lower.hasPrefix($0) }
            })
        return indices.sorted().map { rules[$0] }
    }

    public func match(
        _ process: ProcessSnapshot, in tree: ProcessTree, disabled: Set<ToolID> = []
    ) -> (rule: any ToolRule, match: ToolMatch)? {
        for rule in rules(forExecutable: process.executableName) {
            if let match = rule.identify(process, in: tree) {
                return disabled.contains(rule.id) ? nil : (rule, match)
            }
        }
        return nil
    }
}

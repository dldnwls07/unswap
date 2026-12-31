// Rules only judge: they return matches, evidence and plans, never act.

public enum ToolSupport: Hashable, Sendable {
    case cleanup(supportedMajors: Set<Int>)
    case detectOnly

    public var isCleanupSupported: Bool {
        if case .cleanup = self { return true }
        return false
    }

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
    /// Plan for a cleanup the user starts by hand, checked again right before SIGTERM. Only rules that
    /// `support` cleanup ever reach Safe to Clean (and so auto-clean); this may also admit a detect-only one.
    func manualCleanupPlan(for process: ProcessSnapshot, match: ToolMatch, in tree: ProcessTree) -> CleanupPlan?
    /// Whether stopping `process` by hand may take the dev servers it launched down with it.
    func mayStopDevServers(with process: ProcessSnapshot, in tree: ProcessTree) -> Bool
}

extension ToolRule {
    public var executablePrefixes: [String] { [] }
    public func evidence(for process: ProcessSnapshot, ctx: RuleContext) -> [Evidence] { [] }
    public func cleanupPlan(for match: ToolMatch) -> CleanupPlan? { nil }
    public func manualCleanupPlan(
        for process: ProcessSnapshot, match: ToolMatch, in tree: ProcessTree
    ) -> CleanupPlan? {
        support.allowsCleanup(version: match.version) ? cleanupPlan(for: match) : nil
    }
    public func mayStopDevServers(with process: ProcessSnapshot, in tree: ProcessTree) -> Bool { false }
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

    /// Everything `pid` launched, at any depth; nil past `limit` or on a PPID cycle, so a caller can fail closed.
    public func descendants(of pid: PID, limit: Int = 64) -> [ProcessSnapshot]? {
        var found: [ProcessSnapshot] = []
        var visited: Set<PID> = [pid]
        var pending = children(of: pid)
        while let next = pending.popLast() {
            guard visited.insert(next.id.pid).inserted else { return nil }
            guard found.count < limit else { return nil }
            found.append(next)
            pending += children(of: next.id.pid)
        }
        return found
    }

    /// A detect-only process may be stopped by hand only when everything it launched is known and quiet:
    /// SIGTERM to an `npm exec` wrapper reaches the server it launched. Processes outside every rule have
    /// no socket list (`socketsUnreadable`), so they block too. `devServers` comes from the root's rule.
    public func launchedProcessesAreQuiet(
        _ pid: PID,
        devServers: Bool = false,
        isProtected: (ProcessSnapshot) -> Bool = { _ in false },
        isQuiet: (ProcessSnapshot) -> Bool
    ) -> Bool {
        guard let launched = descendants(of: pid) else { return false }
        return areDescendantsQuiet(launched, devServers: devServers, isProtected: isProtected, isQuiet: isQuiet)
    }

    /// Checks an already-collected descendant list so callers can inspect protection separately without walking twice.
    public func areDescendantsQuiet(
        _ launched: [ProcessSnapshot],
        devServers: Bool = false,
        isProtected: (ProcessSnapshot) -> Bool = { _ in false },
        isQuiet: (ProcessSnapshot) -> Bool
    ) -> Bool {
        launched.allSatisfy { child in
            guard !isProtected(child) else { return false }
            if devServers, DevServer.isHelper(child, in: self) { return true }
            let portsAllowed = devServers
                ? DevServer.listensOnlyAsServer(child, in: self) : child.listeningPorts.isEmpty
            return portsAllowed && child.inboundConnections == 0 && !child.socketsUnreadable
                && isQuiet(child)
        }
    }
}

/// A detect-only server and what it launched (`npm exec` wrapper → server → helper), shown as one row.
public struct LaunchGroup: Equatable, Sendable {
    /// Topmost member of the launch chain; the row keeps its title.
    public let root: PID
    /// Most active member (the root on a tie, or when the root is protected), so an idle wrapper cannot hide
    /// the server it launched.
    public let representative: PID
    /// Every member, root first.
    public let members: [PID]
}

extension ProcessTree {
    /// Groups the processes in `states` by launch chain: a process whose parent is also in `states` joins
    /// its parent's group. Sorted by root PID.
    public func launchGroups(_ states: [PID: ProcessState]) -> [LaunchGroup] {
        func root(of pid: PID) -> PID {
            var current = pid
            var visited: Set<PID> = [pid]
            var chain: [PID] = [pid]
            for _ in 0..<32 {  // ppid chains are short; the bound only guards a corrupt snapshot.
                guard let parent = processes[current]?.parentPID, parent != current,
                      states[parent] != nil else { break }
                if !visited.insert(parent).inserted {
                    guard let start = chain.firstIndex(of: parent) else { return current }
                    return chain[start...].min() ?? current
                }
                chain.append(parent)
                current = parent
            }
            return current
        }
        return Dictionary(grouping: states.keys, by: root).map { root, pids in
            let members = [root] + pids.filter { $0 != root }.sorted()
            // A protected root stays the representative: protection is per tool, and the row's button acts on it.
            let representative = states[root] == .protected ? root : members.max { lhs, rhs in
                (states[lhs]?.activityRank ?? 0) < (states[rhs]?.activityRank ?? 0)
            } ?? root
            return LaunchGroup(root: root, representative: representative, members: members)
        }
        .sorted { $0.root < $1.root }
    }
}

private extension ProcessState {
    var activityRank: Int {
        switch self {
        case .active: 3
        case .observing: 2
        case .idle, .safeToClean: 1
        case .protected, .unknown: 0
        }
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

    /// Rules the user may turn off, in registry order: only detect-only ones; cleanup rules always run.
    public var optionalRuleIDs: [ToolID] { rules.filter { $0.support == .detectOnly }.map(\.id) }

    /// Pass as `ProcessSource.snapshot(argvFor:)`. Uses the same name and prefix matching as `match`,
    /// so prefix rules (`python3.12`) get their argv too.
    public var argvSelector: ArgvSelector { ArgvSelector { !rules(forExecutable: $0).isEmpty } }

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

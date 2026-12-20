// Ports Core depends on; UnswapSystem implements them, tests use fixtures (Notion 02 · 구조 불변식 4).

public protocol ProcessSource: Sendable {
    /// Tier 1 + Tier 2 scan: current-uid processes only. Arguments are filled only for
    /// processes whose executable name `argvFor` selects (rule candidates).
    func snapshot(argvFor selector: ArgvSelector) async throws -> [ProcessSnapshot]
}

/// Which executable names get their argv read. A literal list matches exact names.
public struct ArgvSelector: Sendable, ExpressibleByArrayLiteral {
    public let matches: @Sendable (String) -> Bool

    public init(_ matches: @escaping @Sendable (String) -> Bool) { self.matches = matches }

    public init(arrayLiteral names: String...) {
        let names = Set(names)
        matches = { names.contains($0) }
    }
}

public protocol MemorySource: Sendable {
    func read() async throws -> MemoryStats
}

public enum TerminationOutcome: Hashable, Sendable {
    case exited
    case alreadyExited
    case timedOut
    case failed(String)
}

public protocol ProcessTerminator: Sendable {
    func terminate(_ target: RevalidatedTarget, grace: Duration) async -> TerminationOutcome
}

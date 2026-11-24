// Ports Core depends on; UnswapSystem implements them, tests use fixtures (Notion 02 · 구조 불변식 4).

public protocol ProcessSource: Sendable {
    /// Tier 1 + Tier 2 scan: current-uid processes only. Arguments are filled only for
    /// processes whose executable name is in `argvFor` (rule candidates).
    func snapshot(argvFor executableNames: Set<String>) async throws -> [ProcessSnapshot]
}

public protocol MemorySource: Sendable {
    func read() async throws -> MemoryStats
}

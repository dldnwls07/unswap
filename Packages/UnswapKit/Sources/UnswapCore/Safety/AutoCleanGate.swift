/// Decides when the app may start an automatic cleanup batch. Each ready identity is offered once:
/// a daemon that survives SIGTERM or was skipped stays ready, and without this gate every poll would signal it again.
public struct AutoCleanGate: Sendable {
    private var offered: Set<ProcessIdentity> = []

    public init() {}

    /// True when `ready` holds an identity not offered before; those identities count as offered afterwards.
    public mutating func shouldClean(ready: [ProcessIdentity]) -> Bool {
        // Identities no longer ready are dropped; a later idle episode of the same process is offered again.
        offered.formIntersection(ready)
        let fresh = ready.contains { !offered.contains($0) }
        offered.formUnion(ready)
        return fresh
    }

    public mutating func reset() {
        offered = []
    }
}

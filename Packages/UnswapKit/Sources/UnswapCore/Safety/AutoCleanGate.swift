/// Decides when the app may start an automatic cleanup batch. Each ready identity is offered once:
/// a daemon that survives SIGTERM or was skipped stays ready, and without this gate every poll would signal it again.
public struct AutoCleanGate: Sendable {
    private var offered: Set<ProcessIdentity> = []

    public init() {}

    /// The identities in `ready` not offered before; they count as offered afterwards.
    /// Only these go into the batch, so a survivor is not signaled again when another daemon becomes ready.
    public mutating func freshIdentities(ready: [ProcessIdentity]) -> Set<ProcessIdentity> {
        // Identities no longer ready are dropped; a later idle episode of the same process is offered again.
        offered.formIntersection(ready)
        let fresh = Set(ready).subtracting(offered)
        offered.formUnion(ready)
        return fresh
    }

    public mutating func reset() {
        offered = []
    }
}

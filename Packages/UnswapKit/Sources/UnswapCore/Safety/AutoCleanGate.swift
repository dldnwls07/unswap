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

    /// The automatic batch for one poll: empty unless auto-clean is on and cleanup is allowed right now,
    /// otherwise the Safe to Clean candidates not offered before. Only cleanup-capable rules ever produce
    /// `.safeToClean`, so detect-only tools cannot enter.
    public mutating func batch(
        states: some Sequence<ProcessState>, enabled: Bool, allowed: Bool
    ) -> Set<ProcessIdentity> {
        guard enabled, allowed else { return [] }
        return freshIdentities(ready: states.compactMap { state in
            if case .safeToClean(let candidate) = state { candidate.identity } else { nil }
        })
    }

    public mutating func reset() {
        offered = []
    }
}

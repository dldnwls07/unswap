/// Decides when the app may start an automatic cleanup batch. Each ready identity is offered once:
/// a daemon that survives SIGTERM or was skipped stays ready, and without this gate every poll would signal it again.
public struct AutoCleanGate: Sendable {
    private var offered: Set<ProcessIdentity> = []

    public init() {}

    /// The identities in `ready` not offered before; they count as offered afterwards.
    /// Only these go into the batch, so a survivor is not signaled again when another daemon becomes ready.
    /// `held` identities are ready but held back: never returned, and offered later only if they were not before.
    public mutating func freshIdentities(
        ready: [ProcessIdentity], held: Set<ProcessIdentity> = []
    ) -> Set<ProcessIdentity> {
        // Identities no longer ready are dropped; a later idle episode of the same process is offered again.
        offered.formIntersection(ready)
        let fresh = Set(ready).subtracting(offered).subtracting(held)
        offered.formUnion(fresh)
        return fresh
    }

    /// The automatic batch for one poll: empty unless auto-clean is on and cleanup is allowed right now,
    /// otherwise the Safe to Clean candidates not offered before. Only cleanup-capable rules ever produce
    /// `.safeToClean`, so detect-only tools cannot enter. Tools in `excluding` keep respawning
    /// (`RespawnPattern`) and are held back until the pattern ends.
    public mutating func batch(
        states: some Sequence<ProcessState>, enabled: Bool, allowed: Bool, excluding: Set<ToolID> = []
    ) -> Set<ProcessIdentity> {
        guard enabled, allowed else { return [] }
        let ready = states.compactMap { if case .safeToClean(let candidate) = $0 { candidate } else { nil } }
        return freshIdentities(
            ready: ready.map(\.identity),
            held: Set(ready.lazy.filter { excluding.contains($0.tool) }.map(\.identity)))
    }

    /// Takes back an offer whose batch never started, so nothing was signaled: the identities are offered again.
    public mutating func withdraw(_ identities: Set<ProcessIdentity>) {
        offered.subtract(identities)
    }

    public mutating func reset() {
        offered = []
    }
}

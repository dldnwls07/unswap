/// A tool that keeps coming back right after cleanup, usually because an open IDE restarts its daemon.
/// Stopping it again frees nothing, so automatic cleanup leaves it alone; manual cleanup stays available.
public struct RespawnPattern: Hashable, Sendable {
    /// Cleanups that were followed by a respawn, out of the `cleanups` looked at.
    public let respawns: Int
    public let cleanups: Int

    /// Old cleanups say nothing about today's setup. The limit also ends the exclusion: a tool automatic
    /// cleanup skips adds no new history of its own.
    static let maxAgeSeconds: Int64 = 14 * 24 * 60 * 60
    static let maxCleanups = 5
    static let minCleanups = 3
    static let minRespawnPercent = 80

    /// The pattern for `tool`, or nil when it mostly stays gone or there is too little history.
    /// ponytail: per tool, because history stores no version; Gradle 8 and 9 share one pattern.
    public static func find(
        for tool: ToolID, in history: [CleanupHistoryEntry], now: TimeReading
    ) -> RespawnPattern? {
        let oldest = Int64(now.wall / .seconds(1)) - maxAgeSeconds
        let measured = history.filter {
            $0.tool == tool && $0.measurement != nil && $0.recordedAtEpochSeconds >= oldest
        }
        // Entries of one batch share their time and count as one cleanup.
        let recent = Dictionary(grouping: measured, by: \.recordedAtEpochSeconds)
            .sorted { $0.key > $1.key }
            .prefix(maxCleanups)
        let respawns = recent.filter { $0.value.contains(where: \.respawned) }.count
        guard recent.count >= minCleanups, respawns * 100 >= recent.count * minRespawnPercent else { return nil }
        return RespawnPattern(respawns: respawns, cleanups: recent.count)
    }

    /// Every tool in `history` with a pattern.
    public static func all(in history: [CleanupHistoryEntry], now: TimeReading) -> [ToolID: RespawnPattern] {
        Set(history.map(\.tool)).reduce(into: [:]) { $0[$1] = find(for: $1, in: history, now: now) }
    }
}

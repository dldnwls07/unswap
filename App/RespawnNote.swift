import SwiftUI
import UnswapCore
import UnswapSystem

extension UnswapMonitor {
    /// Core's reading of the loaded history: tools that keep coming back after cleanup.
    var respawnPatterns: [ToolID: RespawnPattern] {
        RespawnPattern.all(in: storedHistory, now: SystemTimeSource().now())
    }
}

/// Inspector note above the Clean button, so the user knows a cleanup may not last.
struct RespawnNote: View {
    let pattern: RespawnPattern
    let autoCleanEnabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Often comes back", systemImage: "arrow.clockwise")
                .fontWeight(.medium)
            Text("""
            It restarted within 10 seconds after \(pattern.respawns) of the last \(pattern.cleanups) cleanups. \
            An open IDE or a running build usually restarts it.
            """)
            if autoCleanEnabled {
                Text("Automatic cleanup skips it for now.")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

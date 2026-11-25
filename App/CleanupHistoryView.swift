import SwiftUI
import UnswapCore

/// Displays recorded cleanup attempts, reclaimed memory measurements, and respawn status.
struct CleanupHistoryView: View {
    let monitor: UnswapMonitor

    var body: some View {
        if monitor.history.isEmpty {
            ContentUnavailableView(
                "No cleanup history yet",
                systemImage: "clock.arrow.circlepath",
                description: Text("Completed and skipped cleanups will appear here.")
            )
        } else {
            List(Array(monitor.history.enumerated()), id: \.offset) { _, entry in
                historyRow(for: entry)
            }
        }
    }

    private func historyRow(for entry: CleanupHistoryEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.tool.displayName)
                        .fontWeight(.semibold)
                    Text("PID \(Int(entry.pid))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if entry.respawned {
                        Text("Respawned")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.14), in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Text(outcomeTitle(for: entry.outcome))
                        .foregroundStyle(outcomeColor(for: entry.outcome))
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(
                        Date(timeIntervalSince1970: TimeInterval(entry.recordedAtEpochSeconds)),
                        format: .dateTime.month().day().hour().minute()
                    )
                    .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            Spacer(minLength: 8)
            if let reclaimed = entry.reclaimedMemoryBytes {
                Text("Reclaimed \(guardianBytes(reclaimed))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
    }

    private func outcomeTitle(for outcome: CleanupHistoryOutcome) -> LocalizedStringKey {
        switch outcome {
        case .exited: "Stopped"
        case .alreadyExited: "Already exited"
        case .timedOut: "Timed out"
        case .skipped: "Skipped"
        case .failed: "Failed"
        }
    }

    private func outcomeColor(for outcome: CleanupHistoryOutcome) -> Color {
        switch outcome {
        case .exited, .alreadyExited: .green
        case .timedOut: .orange
        case .skipped: .secondary
        case .failed: .red
        }
    }
}

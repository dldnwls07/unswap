import AppKit
import SwiftUI
import UnswapCore

/// Displays recorded cleanup attempts, reclaimed memory measurements, and respawn status.
struct CleanupHistoryView: View {
    let monitor: UnswapMonitor
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(spacing: 0) {
            if let issue = monitor.historyIssue {
                Label(issue == .notSaved
                      ? "The last cleanup could not be saved to history."
                      : "Cleanup history could not be read. Clearing history in Settings resets it.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(UnswapTone.caution.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            content
        }
        .onAppear { monitor.refreshHistory() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            monitor.refreshHistory()
        }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if monitor.history.isEmpty {
                ContentUnavailableView(
                    "No cleanup history yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed and skipped cleanups will appear here.")
                )
            } else {
                List(monitor.history) { entry in
                    historyRow(for: entry)
                }
            }
        }
    }

    private func historyRow(for entry: CleanupHistoryEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.tool.displayName)
                        .fontWeight(.semibold)
                    Text("PID \(String(entry.pid))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if entry.respawned {
                        StatusPill("Respawned", tone: .caution, compact: true)
                    }
                }
                HStack(spacing: 6) {
                    Text(outcomeTitle(for: entry.outcome))
                        .foregroundStyle(outcomeColor(for: entry.outcome))
                    Text("·")
                        .foregroundStyle(.secondary)
                    recordedDateText(for: entry.recordedAtEpochSeconds)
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

    private func recordedDateText(for epochSeconds: Int64) -> Text {
        let date = Date(timeIntervalSince1970: TimeInterval(epochSeconds))
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return Text(date, format: .dateTime.month().day().hour().minute())
        }
        return Text(date, format: .dateTime.year().month().day().hour().minute())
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
        case .exited, .alreadyExited: UnswapTone.safe.color
        case .timedOut: UnswapTone.caution.color
        case .skipped: UnswapTone.neutral.color
        case .failed: UnswapTone.critical.color
        }
    }
}

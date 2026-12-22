import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UnswapCore

/// Displays recorded cleanup attempts, reclaimed memory measurements, and respawn status.
struct CleanupHistoryView: View {
    let monitor: UnswapMonitor
    let onOpenSettings: () -> Void
    @State private var filter: HistoryFilter = .all
    @State private var exportError: String?
    @State private var isExporting = false
    @Environment(\.calendar) private var calendar

    private var visible: [CleanupHistoryEntry] { monitor.history.filter(filter.includes) }

    var body: some View {
        VStack(spacing: 0) {
            if monitor.isMeasuringCleanup {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Measuring reclaimed memory…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                Divider()
            }
            if let issue = monitor.historyIssue, issue == .notSaved || !monitor.history.isEmpty {
                HStack(spacing: 8) {
                    Label(issue == .notSaved
                          ? "The last cleanup could not be saved to history."
                          : "Cleanup history could not be read. Clearing history in Settings resets it.",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(UnswapTone.caution.color)
                    Spacer()
                    if issue == .notRead {
                        Button("Open Settings", action: onOpenSettings)
                            .buttonStyle(.link)
                            .font(.callout)
                            .accessibilityIdentifier(UnswapAccessibilityID.historyOpenSettings)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(UnswapTone.caution.calloutFill)
                Divider()
            }
            content
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("Filter", selection: $filter) {
                    ForEach(HistoryFilter.allCases) { option in Text(option.title).tag(option) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier(UnswapAccessibilityID.historyFilter)
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await export(visible) }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .disabled(visible.isEmpty || isExporting)
                .help("Export the shown history as JSON")
                .accessibilityIdentifier(UnswapAccessibilityID.historyExport)
            }
        }
        .alert("Unswap couldn’t complete the action", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: exportError ?? "")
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
                if monitor.historyIssue == .notRead {
                    ContentUnavailableView {
                        Label("Cleanup history unavailable", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("The history file could not be read. Clearing history in Settings resets it.")
                    } actions: {
                        Button("Open Settings", action: onOpenSettings)
                            .unswapControlButtonStyle()
                            .accessibilityIdentifier(UnswapAccessibilityID.historyOpenSettings)
                    }
                } else {
                    ContentUnavailableView(
                        "No cleanup history yet",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Completed and skipped cleanups will appear here.")
                    )
                }
            } else if visible.isEmpty {
                ContentUnavailableView {
                    Label("No matching cleanups", systemImage: "line.3.horizontal.decrease.circle")
                } actions: {
                    Button("Show all") { filter = .all }
                        .unswapControlButtonStyle()
                }
            } else {
                List(visible) { entry in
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
                    Text(verbatim: "·")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    recordedDateText(for: entry.recordedAtEpochSeconds)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                if entry.outcome == .skipped,
                   let code = entry.skipReasonCode,
                   let detail = SkipReason.historyDescription(forCode: code) {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
        .accessibilityElement(children: .combine)
    }

    /// Writes the shown entries as JSON. Entries hold tool, PID, outcome and memory numbers only, never paths.
    private func export(_ entries: [CleanupHistoryEntry]) async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "unswap-history.json"
        let response = if let window = NSApplication.shared.mainWindow ?? NSApplication.shared.keyWindow {
            await panel.beginSheetModal(for: window)
        } else {
            await panel.begin()
        }
        guard response == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(entries).write(to: url, options: .atomic)
        } catch {
            exportError = error.localizedDescription
        }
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

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all, stopped, skipped, needsLook

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .stopped: "Stopped"
        case .skipped: "Skipped"
        case .needsLook: "Needs a look"
        }
    }

    func includes(_ entry: CleanupHistoryEntry) -> Bool {
        switch self {
        case .all: true
        case .stopped: entry.outcome == .exited || entry.outcome == .alreadyExited
        case .skipped: entry.outcome == .skipped
        case .needsLook: entry.outcome == .timedOut || entry.outcome == .failed || entry.respawned
        }
    }
}

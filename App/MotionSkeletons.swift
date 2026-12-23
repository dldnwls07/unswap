import SwiftUI
import UnswapCore

/// Calm Core Animation opacity placeholder used while initial scans populate views.
struct SkeletonBlock: View {
    var width: CGFloat?
    let height: CGFloat
    var cornerRadius: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        UnswapTokens.Shape.card(cornerRadius)
            .fill(.quaternary)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .opacity(reduceMotion ? 0.45 : (dimmed ? 0.30 : 0.72))
            .accessibilityHidden(true)
            .onAppear { syncPulse(reduceMotion: reduceMotion) }
            .onChange(of: reduceMotion) { _, reduced in syncPulse(reduceMotion: reduced) }
    }

    private func syncPulse(reduceMotion: Bool) {
        if reduceMotion {
            let transaction = Transaction(animation: nil)
            withTransaction(transaction) { dimmed = false }
        } else {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                dimmed = true
            }
        }
    }
}

/// Mirrors `MemoryStatusView` layout during initial memory polling.
struct MemoryStatusSkeleton: View {
    var chartHeight: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SkeletonBlock(width: 92, height: 12)
                Spacer()
                SkeletonBlock(width: 112, height: 12)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SkeletonBlock(width: 84, height: 22, cornerRadius: 5)
                SkeletonBlock(width: 68, height: 13)
            }
            SkeletonBlock(height: chartHeight, cornerRadius: 6)
            SkeletonBlock(height: 7, cornerRadius: 4)
                .padding(.bottom, 3)
            ForEach(0..<4, id: \.self) { index in
                HStack {
                    SkeletonBlock(width: 100 + CGFloat((index % 2) * 24), height: 11)
                    Spacer()
                    SkeletonBlock(width: 48, height: 11)
                }
            }
            HStack {
                SkeletonBlock(width: 72, height: 11)
                Spacer()
                SkeletonBlock(width: 52, height: 11)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reading memory…")
    }
}

/// Mirrors `GuardianProcessRow` layout for menu bar and full process list loading states.
struct ProcessListSkeleton: View {
    var compact = false

    private var rowCount: Int { compact ? 3 : 5 }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            ForEach(0..<rowCount, id: \.self) { index in
                HStack(spacing: 10) {
                    SkeletonBlock(width: 18, height: 18, cornerRadius: 4)
                    VStack(alignment: .leading, spacing: 4) {
                        SkeletonBlock(width: compact ? 120 + CGFloat((index % 2) * 28) : 168, height: 12)
                        SkeletonBlock(width: compact ? 88 : 132, height: 10)
                    }
                    Spacer(minLength: 8)
                    SkeletonBlock(width: 52, height: 12)
                }
                .padding(.horizontal, compact ? 0 : 14)
            }
        }
        .padding(.vertical, compact ? 4 : 12)
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scanning development processes…")
    }
}

/// Mirrors `CachesView` summary header and rows during initial disk cache scanning.
struct CacheListSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                SkeletonBlock(width: 240, height: 13)
                SkeletonBlock(width: 310, height: 10)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                ForEach(0..<5, id: \.self) { index in
                    HStack(spacing: 10) {
                        SkeletonBlock(width: 18, height: 18, cornerRadius: 4)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                SkeletonBlock(width: 136 + CGFloat((index % 3) * 24), height: 12)
                                Spacer(minLength: 8)
                                SkeletonBlock(width: 56, height: 12)
                            }
                            SkeletonBlock(width: 180, height: 10)
                            SkeletonBlock(width: 240, height: 9)
                        }
                    }
                }
            }
            .padding(14)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scanning developer caches…")
    }
}

/// Compact inline placeholder used in Dashboard rows while initial scans finish.
struct DashboardValueSkeleton: View {
    var width: CGFloat = 110
    let label: LocalizedStringKey

    var body: some View {
        SkeletonBlock(width: width, height: 12, cornerRadius: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }
}

struct GuardianEmptyState: View {
    let failed: Bool
    let loaded: Bool
    var isPaused = false
    var compact = false

    var body: some View {
        if failed {
            Label("Process information is unavailable", systemImage: "exclamationmark.circle")
                .foregroundStyle(UnswapTokens.secondaryText)
        } else if loaded {
            Text("No supported development processes found").foregroundStyle(UnswapTokens.secondaryText)
        } else if isPaused {
            Label("Scanning paused", systemImage: "pause.circle")
                .font(.caption)
                .foregroundStyle(UnswapTokens.secondaryText)
        } else {
            ProcessListSkeleton(compact: compact)
        }
    }
}

/// Shown while SIGTERM and its grace period run; a batch can take up to 15 s.
struct StoppingIndicator: View {
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text("Cleaning…")
        }
        .foregroundStyle(UnswapTokens.secondaryText)
    }
}

struct BatchCleanConfirmBanner: View {
    let targets: [GuardianProcess]
    var compact = false
    let confirmAccessibilityID: String
    let cancelAccessibilityID: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var totalMemoryBytes: UInt64 {
        targets.reduce(UInt64(0)) { $0 &+ $1.memoryBytes }
    }

    var body: some View {
        let totalText = guardianBytes(totalMemoryBytes)
        let content = VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack {
                Label("Confirm cleanup (^[\(targets.count) process](inflect: true))", systemImage: "checkmark.shield")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(UnswapTone.safe.color)
                Spacer()
                Text(verbatim: totalText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(UnswapTokens.secondaryText)
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 3) {
                ForEach(targets.prefix(compact ? 6 : 8)) { target in
                    HStack(spacing: 6) {
                        Text(verbatim: target.primaryTitle)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(verbatim: "PID \(target.id.pid)")
                            .foregroundStyle(UnswapTokens.secondaryText)
                            .monospacedDigit()
                        Spacer(minLength: 4)
                        Text(verbatim: guardianBytes(target.memoryBytes))
                            .foregroundStyle(UnswapTokens.secondaryText)
                            .monospacedDigit()
                    }
                    .font(.caption2)
                }
                if targets.count > (compact ? 6 : 8) {
                    Text("And ^[\(targets.count - (compact ? 6 : 8)) more process](inflect: true)")
                        .font(.caption2)
                        .foregroundStyle(UnswapTokens.secondaryText)
                }
            }
            Text("Unswap checks for activity again before sending SIGTERM.")
                .font(.caption2)
                .foregroundStyle(UnswapTokens.secondaryText)
            HStack(spacing: 8) {
                Button("Stop \(targets.count)", role: .destructive, action: onConfirm)
                    .unswapProminentButtonStyle()
                    .controlSize(.small)
                    .accessibilityIdentifier(confirmAccessibilityID)
                Button("Cancel", action: onCancel)
                    .unswapControlButtonStyle()
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(cancelAccessibilityID)
                Spacer()
            }
        }
        if compact {
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .calmSurface(tone: .safe)
        } else {
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(UnswapTone.safe.calloutFill)
        }
    }
}

struct BatchCleanupSummary: Equatable {
    let stopped: Int
    let skipped: Int
    let timedOut: Int
    let failed: Int
    let unavailable: Int
    private let allWereUnavailable: Bool

    static let allUnavailable = BatchCleanupSummary(
        stopped: 0, skipped: 0, timedOut: 0, failed: 0, unavailable: 0, allWereUnavailable: true
    )

    init(results: [CleanupResult], unavailableCount: Int = 0) {
        stopped = results.count { [.exited, .alreadyExited].contains($0.outcome) }
        skipped = results.count { $0.outcome == .skipped }
        timedOut = results.count { $0.outcome == .timedOut }
        failed = results.count { $0.outcome == .failed }
        unavailable = unavailableCount
        allWereUnavailable = false
    }

    private init(
        stopped: Int, skipped: Int, timedOut: Int, failed: Int, unavailable: Int, allWereUnavailable: Bool
    ) {
        self.stopped = stopped
        self.skipped = skipped
        self.timedOut = timedOut
        self.failed = failed
        self.unavailable = unavailable
        self.allWereUnavailable = allWereUnavailable
    }

    var tone: UnswapTone {
        if failed > 0 { return .critical }
        if timedOut > 0 || skipped > 0 || unavailable > 0 || allWereUnavailable { return .caution }
        return .safe
    }

    var symbolName: String {
        switch tone {
        case .safe: "checkmark.circle.fill"
        case .caution: "exclamationmark.triangle.fill"
        case .critical: "xmark.circle.fill"
        default: "info.circle"
        }
    }

    var summaryText: LocalizedStringKey {
        if allWereUnavailable {
            return "Those processes were no longer ready to clean."
        }
        let issues = timedOut + failed
        let totalSkipped = skipped + unavailable
        if issues > 0 && totalSkipped > 0 {
            return "Stopped \(stopped), skipped \(totalSkipped), \(issues) failed or timed out."
        }
        if issues > 0 {
            return "Stopped \(stopped), \(issues) failed or timed out."
        }
        if totalSkipped > 0 {
            return "Stopped \(stopped), skipped \(totalSkipped)."
        }
        return "Stopped ^[\(stopped) process](inflect: true)."
    }
}

struct GuardianCleanupBanner: View {
    let singleResult: CleanupResult?
    let batchSummary: BatchCleanupSummary?
    var compact = false
    var dismissAccessibilityID: String?
    let onDismiss: () -> Void

    var body: some View {
        if let message = displayMessage {
            let tone = displayTone
            let row = HStack(spacing: 8) {
                Label(message, systemImage: displaySymbol)
                    .font(.caption)
                    .foregroundStyle(tone.color)
                Spacer()
                dismissButton
            }
            if compact {
                row.padding(.horizontal, 10).padding(.vertical, 6).calmSurface(tone: tone)
            } else {
                row.padding(.horizontal, 14).padding(.vertical, 8).background(tone.calloutFill)
            }
        }
    }

    @ViewBuilder
    private var dismissButton: some View {
        if let dismissAccessibilityID {
            Button("Dismiss", action: onDismiss)
                .buttonStyle(PressScaleButtonStyle())
                .font(.caption)
                .accessibilityIdentifier(dismissAccessibilityID)
        } else {
            Button("Dismiss", action: onDismiss)
                .buttonStyle(PressScaleButtonStyle())
                .font(.caption)
        }
    }

    private var displayMessage: LocalizedStringKey? {
        if let batchSummary { return batchSummary.summaryText }
        return singleResult?.summaryText
    }

    private var displayTone: UnswapTone {
        if let batchSummary { return batchSummary.tone }
        return singleResult?.tone ?? .neutral
    }

    private var displaySymbol: String {
        if let batchSummary { return batchSummary.symbolName }
        return singleResult?.symbolName ?? "info.circle"
    }
}

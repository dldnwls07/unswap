import AppKit
import Charts
import SwiftUI
import UnswapCore
import UnswapSystem

struct MemoryStatusView: View {
    let monitor: UnswapMonitor
    var chartHeight: CGFloat = 72

    var body: some View {
        Group {
            if let stats = monitor.current {
                VStack(alignment: .leading, spacing: 10) {
                    headerRow(for: stats)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(guardianBytes(stats.usedBytes))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text("of \(guardianBytes(stats.totalBytes))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    chartArea(for: stats)
                    if let breakdown = stats.breakdown, stats.totalBytes > 0 {
                        MemoryBreakdownView(breakdown: breakdown, totalBytes: stats.totalBytes)
                    }
                    HStack {
                        Text("Swap used")
                        Spacer()
                        Text(verbatim: guardianBytes(stats.swapUsedBytes)).monospacedDigit()
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                }
            } else if monitor.failed {
                Label("Memory information is unavailable", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            } else if monitor.isPaused {
                Label("Scanning paused", systemImage: "pause.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                MemoryStatusSkeleton(chartHeight: chartHeight)
            }
        }
        .motionStateAnimation(value: monitor.current != nil)
    }

    private func headerRow(for stats: MemoryStats) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Memory usage")
                .font(.subheadline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            HStack(spacing: 6) {
                Label(stats.pressure.title, systemImage: "circle.fill")
                    .foregroundStyle(Color(nsColor: stats.pressure.color))
                    .font(.subheadline.weight(.semibold))
                    .motionStateAnimation(value: stats.pressure)
                if let percent = stats.pressurePercent {
                    // Labelled: a bare "24%" next to "Room available" read as 24% of memory free.
                    Text("Pressure \(percent)%")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                        .monospacedDigit()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pressureAccessibilityLabel(for: stats))
        }
    }

    private func pressureAccessibilityLabel(for stats: MemoryStats) -> Text {
        let titleText = String(localized: stats.pressure.titleResource)
        if let percent = stats.pressurePercent {
            return Text("Memory pressure \(titleText), \(percent)%")
        } else {
            return Text("Memory pressure \(titleText)")
        }
    }

    private func chartArea(for stats: MemoryStats) -> some View {
        let shape = UnswapTokens.Shape.card(UnswapTokens.Radius.chart)
        return VStack(alignment: .trailing, spacing: 3) {
            if monitor.samples.count > 1 {
                let accent = Color(nsColor: stats.pressure.color)
                Chart(monitor.samples) { sample in
                    AreaMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                        .foregroundStyle(LinearGradient(
                            colors: [accent.opacity(0.26), accent.opacity(0.03)],
                            startPoint: .top, endPoint: .bottom
                        ))
                    LineMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                }
                .chartXScale(domain: Self.xDomain(for: monitor.samples))
                .chartYScale(domain: 0...Double(max(stats.totalBytes, 1)))
                .chartXAxis(.hidden).chartYAxis(.hidden)
                .chartPlotStyle { $0.frame(maxWidth: .infinity) }
                .frame(maxWidth: .infinity).frame(height: chartHeight)
                .background(.quaternary.opacity(0.22), in: shape).clipShape(shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            } else {
                Text("Collecting samples…")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: chartHeight)
                    .background(.quaternary.opacity(0.16), in: shape)
                    .overlay(shape.strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
            }
            Text("Last 15 min").font(.caption2).foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory usage over the last 15 minutes")
        .accessibilityValue(
            monitor.samples.count > 1
                ? Text("\(guardianBytes(stats.usedBytes)) of \(guardianBytes(stats.totalBytes))")
                : Text("Collecting samples…")
        )
    }

    private static func xDomain(for samples: [UnswapMonitor.Sample]) -> ClosedRange<Double> {
        guard let first = samples.first?.id, let last = samples.last?.id else { return 0...1 }
        return first...max(last, first + 1)
    }
}

struct MenuBarStatusLabel: View {
    let monitor: UnswapMonitor

    var body: some View {
        MemoryMenuLabel(
            pressure: monitor.current?.pressure,
            pressurePercent: monitor.current?.pressurePercent,
            isPaused: monitor.isPaused
        )
        .opacity(monitor.isPaused ? 0.4 : 1)
        .motionStateAnimation(value: monitor.isPaused)
    }
}

struct MenuBarPopoverContent: View {
    let monitor: UnswapMonitor
    @Binding var backgroundMode: BackgroundMode
    let onShowPage: (AppPage) -> Void
    let onRevealProcess: (ProcessIdentity) -> Void
    let onQuit: () -> Void
    @State private var confirmingBatchIDs: Set<ProcessIdentity>?
    @State private var screenVisibleHeight: CGFloat?
    @State private var bodyContentHeight: CGFloat = 0

    private var quitHelp: LocalizedStringKey {
        backgroundMode.keepsRunningOnQuitShortcut ? "Quit Unswap (⌥⌘Q)" : "Quit Unswap (⌘Q)"
    }

    private var popoverBodyMaxHeight: CGFloat {
        let visibleHeight = screenVisibleHeight
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.height
            ?? 800
        return max(320, min(620, visibleHeight - 140))
    }

    var body: some View {
        let maxBodyHeight = popoverBodyMaxHeight
        let clampedHeight = min(bodyContentHeight > 0 ? bodyContentHeight : 340, maxBodyHeight)
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            ScrollView(.vertical) {
                popoverBody
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        if abs(newHeight - bodyContentHeight) > 0.5 {
                            bodyContentHeight = newHeight
                        }
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: clampedHeight)
            .frame(maxHeight: maxBodyHeight)
        }
        .padding(14)
        .frame(width: 340)
        .background(
            WindowScreenObserver { height in
                if screenVisibleHeight != height {
                    screenVisibleHeight = height
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        )
        .motionSpringAnimation(value: monitor.isPaused)
        .onAppear { monitor.setVisible(true, surface: .panel) }
        .onDisappear {
            confirmingBatchIDs = nil
            monitor.setVisible(false, surface: .panel)
        }
        .onChange(of: monitor.readyProcesses.map(\.id)) { _, ids in
            if let pending = confirmingBatchIDs, pending.isDisjoint(with: ids) {
                confirmingBatchIDs = nil
            }
        }
        .onChange(of: monitor.canClean) { _, allowed in
            if !allowed { confirmingBatchIDs = nil }
        }
    }

    private var headerBar: some View {
        HStack {
            Text("Unswap").font(.headline)
            Spacer()
            GlassControlGroup(spacing: 10, horizontalPadding: 10, verticalPadding: 4) {
                BackgroundModePopoverButton(selection: $backgroundMode, arrowEdge: .bottom)
                Button {
                    onShowPage(.dashboard)
                } label: {
                    Label("Open Unswap", systemImage: "macwindow")
                        .labelStyle(.iconOnly)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .help("Open Unswap (⌘O)")
                .keyboardShortcut("o", modifiers: .command)
                .accessibilityIdentifier(UnswapAccessibilityID.menuBarOpenMain)

                Divider()
                    .frame(height: 12)

                Button(action: onQuit) {
                    Label("Quit Unswap", systemImage: "power")
                        .labelStyle(.iconOnly)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .help(quitHelp)
                .accessibilityIdentifier(UnswapAccessibilityID.menuBarQuit)
            }
            .buttonStyle(IconControlButtonStyle())
            .foregroundStyle(.secondary)
        }
    }

    private var popoverBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            if monitor.isPaused { pausedBanner.motionBannerTransition() }
            MemoryStatusView(monitor: monitor)
            Divider()
            guardianSummary
        }
    }

    private var guardianSummary: some View {
        let ready = monitor.readyProcesses
        let readyCount = ready.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Development processes").font(.headline)
                Spacer()
                if let rows = monitor.processes, !rows.isEmpty {
                    let totalCount = rows.reduce(0) { $0 + $1.processCount }
                    let countLabel: Text = totalCount > rows.count
                        ? Text("^[\(totalCount) process](inflect: true) in total")
                        : Text("^[\(rows.count) process](inflect: true)")
                    Text(verbatim: "\(rows.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .help(countLabel)
                        .accessibilityLabel(countLabel)
                }
            }
            if monitor.scanDelayed {
                ScanDelayedBanner(compact: true).motionBannerTransition()
            }
            if monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil {
                GuardianCleanupBanner(
                    singleResult: monitor.lastCleanupResult,
                    batchSummary: monitor.lastBatchSummary,
                    compact: true,
                    dismissAccessibilityID: UnswapAccessibilityID.menuBarCleanupDismiss
                ) { monitor.dismissCleanupResult() }
                .motionBannerTransition()
            }
            if let rows = monitor.processes, !rows.isEmpty {
                guardianRows(rows: rows, ready: ready, readyCount: readyCount)
            } else {
                GuardianEmptyState(
                    failed: monitor.processScanFailed,
                    loaded: monitor.processes != nil,
                    isPaused: monitor.isPaused,
                    compact: true
                )
            }
        }
        .motionSpringAnimation(value: readyCount > 0)
        .motionSpringAnimation(value: confirmingBatchIDs != nil)
        .motionSpringAnimation(value: monitor.scanDelayed)
        .motionSpringAnimation(value: monitor.lastCleanupResult != nil || monitor.lastBatchSummary != nil)
        .motionStateAnimation(value: monitor.processes != nil)
    }

    @ViewBuilder
    private func guardianRows(rows: [GuardianProcess], ready: [GuardianProcess], readyCount: Int) -> some View {
        readyControlBanner(ready: ready, readyCount: readyCount)
        ForEach(rows.prefix(4)) { row in
            Button {
                onRevealProcess(row.id)
            } label: {
                GuardianProcessRow(process: row, compact: true)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
            }
            .buttonStyle(InteractiveRowButtonStyle(cornerRadius: 8))
        }
        if rows.count > 4 {
            Button("View all \(rows.count) processes") {
                onShowPage(.processes)
            }
            .buttonStyle(.link)
            .font(.caption)
            .accessibilityIdentifier(UnswapAccessibilityID.menuBarViewAllProcesses)
        }
    }

    @ViewBuilder
    private func readyControlBanner(ready: [GuardianProcess], readyCount: Int) -> some View {
        let confirmingTargets = confirmingBatchIDs.map { ids in ready.filter { ids.contains($0.id) } } ?? []
        if !confirmingTargets.isEmpty, monitor.canClean {
            BatchCleanConfirmBanner(
                targets: confirmingTargets,
                compact: true,
                confirmAccessibilityID: UnswapAccessibilityID.menuBarCleanReadyConfirm,
                cancelAccessibilityID: UnswapAccessibilityID.menuBarCleanReadyCancel,
                onConfirm: {
                    let targetIDs = Set(confirmingTargets.map(\.id))
                    confirmingBatchIDs = nil
                    Task { await monitor.cleanAllReady(only: targetIDs) }
                },
                onCancel: { confirmingBatchIDs = nil }
            )
            .motionBannerTransition()
        } else if readyCount > 0 {
            HStack {
                Text("\(readyCount) ready to clean")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                if monitor.cleaningBatch {
                    StoppingIndicator().font(.caption).motionActionTransition()
                } else {
                    Button("Clean ready (\(readyCount))") {
                        confirmingBatchIDs = Set(ready.map(\.id))
                    }
                    .unswapControlButtonStyle()
                    .controlSize(.small)
                    .font(.caption)
                    .disabled(!monitor.canClean)
                    .accessibilityIdentifier(UnswapAccessibilityID.menuBarCleanReady)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .calmSurface(tone: .safe)
            .motionBannerTransition()
        }
    }

    private var pausedBanner: some View {
        PausedScanBanner(resumeAccessibilityID: UnswapAccessibilityID.menuBarResume) {
            monitor.setPaused(false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .calmSurface(tone: .caution)
        .accessibilityIdentifier(UnswapAccessibilityID.menuBarPausedBanner)
    }
}

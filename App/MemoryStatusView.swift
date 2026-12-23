import AppKit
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
                            .foregroundStyle(UnswapTokens.secondaryText)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    MemorySparklineView(
                        samples: monitor.samples,
                        totalBytes: stats.totalBytes,
                        currentUsedBytes: stats.usedBytes,
                        accent: Color(nsColor: stats.pressure.color),
                        chartHeight: chartHeight
                    )
                    if let breakdown = stats.breakdown, stats.totalBytes > 0 {
                        MemoryBreakdownView(breakdown: breakdown, totalBytes: stats.totalBytes)
                    }
                    HStack {
                        Text("Swap used")
                        Spacer()
                        Text(verbatim: guardianBytes(stats.swapUsedBytes)).monospacedDigit()
                    }
                    .font(.subheadline).foregroundStyle(UnswapTokens.secondaryText)
                    .accessibilityElement(children: .combine)
                }
            } else if monitor.failed {
                Label("Memory information is unavailable", systemImage: "exclamationmark.circle")
                    .foregroundStyle(UnswapTokens.secondaryText)
            } else if monitor.isPaused {
                Label("Scanning paused", systemImage: "pause.circle")
                    .font(.caption)
                    .foregroundStyle(UnswapTokens.secondaryText)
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
                Label(stats.pressure.title, systemImage: stats.pressure.symbolName)
                    .foregroundStyle(Color(nsColor: stats.pressure.color))
                    .font(.subheadline.weight(.semibold))
                    .motionStateAnimation(value: stats.pressure)
                if let percent = stats.pressurePercent {
                    // Labelled: a bare "24%" next to "Room available" read as 24% of memory free.
                    Text("Pressure \(percent)%")
                        .foregroundStyle(UnswapTokens.secondaryText)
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
}

struct MenuBarStatusLabel: View {
    let monitor: UnswapMonitor
    @AppStorage(MenuBarStyle.storageKey) private var style = MenuBarStyle.pressure

    var body: some View {
        MemoryMenuLabel(
            pressure: monitor.current?.pressure,
            pressurePercent: monitor.current?.pressurePercent,
            isPaused: monitor.isPaused,
            quietWhenNormal: style == .quiet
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
        // Dark windows behind the panel dimmed it in light mode: green, link and icon colors fell below 3:1.
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.75))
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
            Divider()
            cachesGlanceRow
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
                        .foregroundStyle(UnswapTokens.secondaryText)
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
                let readyBytes = ready.reduce(UInt64(0)) { $0 &+ $1.memoryBytes }
                Text("\(readyCount) ready to clean · \(guardianBytes(readyBytes))")
                    .font(.caption)
                    .foregroundStyle(UnswapTokens.secondaryText)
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

private extension MenuBarPopoverContent {
    var cachesGlanceRow: some View {
        Button {
            onShowPage(.caches)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "internaldrive").foregroundStyle(.secondary)
                    .frame(width: 18).accessibilityHidden(true)
                Text("Developer caches").font(.subheadline.weight(.medium))
                Spacer(minLength: 8)
                cachesGlanceSummary.font(.caption).monospacedDigit().lineLimit(1)
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .padding(.horizontal, 6).padding(.vertical, 5).contentShape(Rectangle())
        }
        .buttonStyle(InteractiveRowButtonStyle(cornerRadius: 8))
        .accessibilityIdentifier(UnswapAccessibilityID.menuBarOpenCaches)
    }

    @ViewBuilder
    var cachesGlanceSummary: some View {
        if let entries = monitor.cacheMonitor.caches {
            let removed = monitor.cacheMonitor.pendingRemovedCacheIDs
            let active = removed.isEmpty ? entries : entries.filter { !removed.contains($0.id) }
            if active.isEmpty {
                Text("No developer caches found").foregroundStyle(UnswapTokens.secondaryText)
            } else {
                let safeBytes = active.filter { $0.verdict == .safe }.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }
                if safeBytes > 0 {
                    Text("\(cacheBytes(safeBytes)) safe").foregroundStyle(UnswapTone.safe.color)
                } else {
                    Text(verbatim: cacheBytes(active.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }))
                        .foregroundStyle(UnswapTokens.secondaryText)
                }
            }
        } else {
            Text("Scanning…").foregroundStyle(UnswapTokens.secondaryText)
        }
    }
}

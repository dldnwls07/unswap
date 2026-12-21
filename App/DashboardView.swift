import AppKit
import SwiftUI
import UnswapSystem

/// Stats-inspired Dashboard overview showing Mac hardware, memory status, processes, and disk capacity.
struct DashboardView: View {
    let monitor: UnswapMonitor
    let onOpenProcesses: () -> Void
    let onOpenCaches: () -> Void
    let onOpenMemory: () -> Void
    let onOpenHistory: () -> Void

    private static let diskFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useGB, .useTB]
        return formatter
    }()

    private static let memoryFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowedUnits = [.useGB, .useTB]
        return formatter
    }()

    var body: some View {
        Form {
            if monitor.isPaused {
                Section {
                    PausedScanBanner { monitor.setPaused(false) }
                        .motionBannerTransition()
                }
            }
            Section {
                memoryHeadroomRow
                processesRow
                cachesRow
                historyRow
            } header: {
                VStack(alignment: .leading, spacing: 0) {
                    heroHeader
                    Text("Unswap status")
                }
            }

            Section("This Mac") {
                processorRow
                memoryRow
                diskRow
                if let modelIdentifier = monitor.hardware.modelIdentifier {
                    modelIdentifierRow(modelIdentifier)
                }
            }

            Section {
                uptimeRow
            }
        }
        .formStyle(.grouped)
        .motionSpringAnimation(value: monitor.isPaused)
        .navigationTitle("Dashboard")
        .onAppear { monitor.refreshHistory() }
    }
}

private extension DashboardView {
    var heroHeader: some View {
        VStack(spacing: 8) {
            if let computerIcon = NSImage(named: NSImage.computerName) {
                Image(nsImage: computerIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 84, height: 84)
            } else {
                Image(systemName: "laptopcomputer")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: monitor.hardware.modelName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
            Text("macOS \(monitor.hardware.osVersion)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .textCase(nil)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 16)
    }

    var processorRow: some View {
        LabeledContent("Processor") {
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: monitor.hardware.chipName)
                let physical = monitor.hardware.physicalCores
                let logical = monitor.hardware.logicalCores
                Text("^[\(physical) core](inflect: true), ^[\(logical) thread](inflect: true)")
                    .foregroundStyle(.secondary)
                ForEach(monitor.hardware.coreTiers, id: \.self) { tier in
                    Text(coreTierLabel(tier))
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.trailing)
        }
    }

    var memoryHeadroomRow: some View {
        LabeledContent("Memory headroom") {
            HStack(spacing: 10) {
                memoryHeadroomSummary
                Button("View", action: onOpenMemory)
                    .buttonStyle(.link)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("View memory")
                    .accessibilityIdentifier(UnswapAccessibilityID.dashboardViewMemory)
            }
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    var memoryHeadroomSummary: some View {
        if let stats = monitor.current {
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    StatusPill(stats.pressure.title, tone: stats.pressure.tone, compact: true)
                    // A "headroom" row shows what is free; used-of-total read as free space here.
                    let available = stats.breakdown?.availableBytes
                        ?? stats.totalBytes - min(stats.usedBytes, stats.totalBytes)
                    Text("\(guardianBytes(available)) available of \(guardianBytes(stats.totalBytes))")
                        .monospacedDigit()
                        .lineLimit(1)
                }
                if let breakdown = stats.breakdown, stats.totalBytes > 0 {
                    MemoryBreakdownBar(breakdown: breakdown, totalBytes: stats.totalBytes, height: 6)
                        .frame(maxWidth: 200)
                }
                Text("Swap \(guardianBytes(stats.swapUsedBytes))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .multilineTextAlignment(.trailing)
        } else if monitor.failed {
            Text("Memory information is unavailable")
                .foregroundStyle(.secondary)
        } else if monitor.isPaused {
            Text("Scanning paused")
                .foregroundStyle(.secondary)
        } else {
            DashboardValueSkeleton(width: 140, label: "Reading memory…")
        }
    }

    var memoryRow: some View {
        LabeledContent("Memory") {
            Text(verbatim: Self.memoryFormatter.string(
                fromByteCount: Int64(clamping: monitor.hardware.totalMemoryBytes)
            ))
            .monospacedDigit()
        }
    }

    var processesRow: some View {
        LabeledContent("Development processes") {
            HStack(spacing: 10) {
                processesSummaryText
                    .multilineTextAlignment(.trailing)
                Button("View", action: onOpenProcesses)
                    .buttonStyle(.link)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("View development processes")
                    .accessibilityIdentifier(UnswapAccessibilityID.dashboardViewProcesses)
            }
            .accessibilityElement(children: .contain)
        }
    }

    @ViewBuilder
    var processesSummaryText: some View {
        if let rows = monitor.processes {
            let readyCount = monitor.readyCount
            let processCount = rows.reduce(0) { $0 + $1.processCount }
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(rows.count) detected").monospacedDigit()
                if processCount > rows.count {
                    Text("^[\(processCount) process](inflect: true) in total")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if readyCount > 0 {
                    Text("\(readyCount) ready to clean")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        } else if monitor.processScanFailed {
            Text("Process information is unavailable")
                .foregroundStyle(.secondary)
        } else if monitor.isPaused {
            Text("Scanning paused")
                .foregroundStyle(.secondary)
        } else {
            DashboardValueSkeleton(width: 96, label: "Scanning development processes…")
        }
    }

    var cachesRow: some View {
        LabeledContent("Developer caches") {
            HStack(spacing: 10) {
                if let entries = monitor.cacheMonitor.caches {
                    let removed = monitor.cacheMonitor.pendingRemovedCacheIDs
                    let activeEntries = removed.isEmpty ? entries : entries.filter { !removed.contains($0.id) }
                    if activeEntries.isEmpty {
                        Text("No developer caches found")
                            .foregroundStyle(.secondary)
                    } else {
                        let totalBytes = activeEntries.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }
                        let sizeText = cacheBytes(totalBytes)
                        Text("^[\(activeEntries.count) cache](inflect: true) · \(sizeText)")
                            .lineLimit(1)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                } else {
                    DashboardValueSkeleton(width: 112, label: "Scanning developer caches…")
                }
                Button("View", action: onOpenCaches)
                    .buttonStyle(.link)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("View developer caches")
                    .accessibilityIdentifier(UnswapAccessibilityID.dashboardViewCaches)
            }
            .accessibilityElement(children: .contain)
        }
    }

    var historyRow: some View {
        LabeledContent("Cleanup history") {
            HStack(spacing: 10) {
                let count = monitor.historySummary.totalCount
                let totalReclaimed = monitor.historySummary.totalReclaimedMemoryBytes
                VStack(alignment: .trailing, spacing: 2) {
                    Group {
                        if monitor.historyIssue == .notRead {
                            Text("Unavailable")
                                .foregroundStyle(UnswapTone.caution.color)
                        } else if totalReclaimed > 0 {
                            Text("^[\(count) record](inflect: true) · \(guardianBytes(totalReclaimed)) reclaimed")
                                .foregroundStyle(count == 0 ? .secondary : .primary)
                        } else {
                            Text("^[\(count) record](inflect: true)")
                                .foregroundStyle(count == 0 ? .secondary : .primary)
                        }
                    }
                    .lineLimit(2)
                    .monospacedDigit()
                    if monitor.historyIssue == .notSaved {
                        Label("Last cleanup not saved", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(UnswapTone.caution.color)
                    }
                }
                .multilineTextAlignment(.trailing)
                Button("View", action: onOpenHistory)
                    .buttonStyle(.link)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("View cleanup history")
                    .accessibilityIdentifier(UnswapAccessibilityID.dashboardViewHistory)
            }
            .accessibilityElement(children: .contain)
        }
    }

    var diskRow: some View {
        LabeledContent("Disk") {
            VStack(alignment: .trailing, spacing: 2) {
                let totalText = Self.diskFormatter.string(
                    fromByteCount: Int64(clamping: monitor.disk.totalBytes)
                )
                let availText = Self.diskFormatter.string(
                    fromByteCount: Int64(clamping: monitor.disk.availableBytes)
                )
                Text(verbatim: monitor.disk.name)
                Text("\(availText) available of \(totalText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .multilineTextAlignment(.trailing)
        }
    }

    func modelIdentifierRow(_ identifier: String) -> some View {
        LabeledContent("Model identifier") {
            Text(verbatim: identifier)
                .monospacedDigit()
        }
    }

    var uptimeRow: some View {
        LabeledContent("Uptime") {
            if let bootTime = monitor.hardware.bootTime {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    uptimeText(HardwareInfoReader.uptime(since: bootTime, now: context.date))
                }
            } else {
                Text("Unknown")
                    .foregroundStyle(.secondary)
            }
        }
    }
    func uptimeText(_ duration: HardwareSummary.UptimeDuration) -> some View {
        Group {
            if duration.days > 0 {
                Text("\(duration.days)d \(duration.hours)h")
            } else if duration.hours > 0 {
                Text("\(duration.hours)h \(duration.minutes)m")
            } else {
                Text("\(duration.minutes)m")
            }
        }
        .monospacedDigit()
    }

    func coreTierLabel(_ tier: HardwareSummary.CoreTier) -> LocalizedStringKey {
        switch tier.name.lowercased() {
        case "performance":
            "^[\(tier.count) performance core](inflect: true)"
        case "efficiency":
            "^[\(tier.count) efficiency core](inflect: true)"
        case "super":
            "^[\(tier.count) super core](inflect: true)"
        default:
            "^[\(tier.count) \(tier.name) core](inflect: true)"
        }
    }
}

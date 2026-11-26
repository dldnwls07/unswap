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
            Section {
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
        .navigationTitle("Dashboard")
    }

    private var heroHeader: some View {
        VStack(spacing: 8) {
            if let computerIcon = NSImage(named: NSImage.computerName) {
                Image(nsImage: computerIcon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 84, height: 84)
            } else {
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 56))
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

    private var processorRow: some View {
        LabeledContent("Processor") {
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: monitor.hardware.chipName)
                Text("\(monitor.hardware.physicalCores) cores, \(monitor.hardware.logicalCores) threads")
                    .foregroundStyle(.secondary)
                ForEach(monitor.hardware.coreTiers, id: \.self) { tier in
                    Text(coreTierLabel(tier))
                        .foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.trailing)
        }
    }

    private var memoryRow: some View {
        LabeledContent("Memory") {
            HStack(spacing: 10) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: Self.memoryFormatter.string(
                        fromByteCount: Int64(clamping: monitor.hardware.totalMemoryBytes)
                    ))
                    if let stats = monitor.current {
                        Text("\(guardianBytes(stats.usedBytes)) used · Swap \(guardianBytes(stats.swapUsedBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.trailing)
                Button("View", action: onOpenMemory)
                    .buttonStyle(.link)
            }
        }
    }

    private var processesRow: some View {
        LabeledContent("Development processes") {
            HStack(spacing: 10) {
                processesSummaryText
                    .multilineTextAlignment(.trailing)
                Button("View", action: onOpenProcesses)
                    .buttonStyle(.link)
            }
        }
    }

    @ViewBuilder
    private var processesSummaryText: some View {
        if let rows = monitor.processes {
            let readyCount = rows.filter(\.ready).count
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(rows.count) detected")
                if readyCount > 0 {
                    Text("\(readyCount) meet cleanup criteria")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else if monitor.processScanFailed {
            Text("Process information is unavailable")
                .foregroundStyle(.secondary)
        } else {
            Text("Scanning development processes…")
                .foregroundStyle(.secondary)
        }
    }

    private var cachesRow: some View {
        LabeledContent("Developer caches") {
            HStack(spacing: 10) {
                if let entries = monitor.caches {
                    if entries.isEmpty {
                        Text("No developer caches found")
                            .foregroundStyle(.secondary)
                    } else {
                        let totalBytes = entries.reduce(UInt64(0)) { $0 &+ $1.sizeBytes }
                        let sizeText = Self.diskFormatter.string(fromByteCount: Int64(clamping: totalBytes))
                        Text("\(entries.count) caches · \(sizeText)")
                    }
                } else {
                    Text("Scanning developer caches…")
                        .foregroundStyle(.secondary)
                }
                Button("View", action: onOpenCaches)
                    .buttonStyle(.link)
            }
        }
    }

    private var historyRow: some View {
        LabeledContent("Cleanup history") {
            HStack(spacing: 10) {
                let count = monitor.history.count
                let totalReclaimed = monitor.history.reduce(UInt64(0)) { $0 &+ ($1.reclaimedMemoryBytes ?? 0) }
                Group {
                    if totalReclaimed > 0 {
                        Text("\(count) records · \(guardianBytes(totalReclaimed)) reclaimed")
                    } else {
                        Text("\(count) records")
                    }
                }
                .foregroundStyle(count == 0 ? .secondary : .primary)
                Button("View", action: onOpenHistory)
                    .buttonStyle(.link)
            }
        }
    }

    private var diskRow: some View {
        LabeledContent("Disk") {
            VStack(alignment: .trailing, spacing: 2) {
                let totalText = Self.diskFormatter.string(
                    fromByteCount: Int64(clamping: monitor.hardware.diskTotalBytes)
                )
                let availText = Self.diskFormatter.string(
                    fromByteCount: Int64(clamping: monitor.hardware.diskAvailableBytes)
                )
                Text(verbatim: "\(monitor.hardware.diskName) (\(totalText))")
                Text("\(availText) available of \(totalText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.trailing)
        }
    }

    private func modelIdentifierRow(_ identifier: String) -> some View {
        LabeledContent("Model identifier") {
            Text(verbatim: identifier)
                .monospacedDigit()
        }
    }

    private var uptimeRow: some View {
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

    private func uptimeText(_ duration: HardwareSummary.UptimeDuration) -> some View {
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

    private func coreTierLabel(_ tier: HardwareSummary.CoreTier) -> LocalizedStringKey {
        switch tier.name.lowercased() {
        case "performance":
            "\(tier.count) performance cores"
        case "efficiency":
            "\(tier.count) efficiency cores"
        case "super":
            "\(tier.count) super cores"
        default:
            "\(tier.count) \(tier.name) cores"
        }
    }
}

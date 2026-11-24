import AppKit
import Charts
import SwiftUI
import UnswapCore
import UnswapSystem

@Observable
final class UnswapMonitor {
    struct Sample: Identifiable {
        let id: Double
        let usedBytes: UInt64
    }

    private let started = ContinuousClock().now
    private(set) var current: MemoryStats?
    private(set) var samples: [Sample] = []
    private(set) var failed = false
    private(set) var processes: [GuardianProcess]?
    private(set) var processScanFailed = false
    private(set) var settings = SettingsStore().current()
    private let guardian = GuardianScanner()
    private let settingsStore = SettingsStore()
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var panelVisible = false

    init() { startPolling() }

    func setPanelVisible(_ visible: Bool) {
        guard visible != panelVisible else { return }
        panelVisible = visible
        startPolling()
    }

    var idleMinutes: Int { Int(settings.idleThreshold / .seconds(60)) }

    func setProtection(_ protected: Bool, for tool: ToolID) {
        var tools = settings.protectedTools
        if protected { tools.insert(tool) } else { tools.remove(tool) }
        updateGuardian(idleMinutes: idleMinutes, protectedTools: tools, disabledRules: settings.disabledRules)
    }

    func updateGuardian(idleMinutes: Int, protectedTools: Set<ToolID>, disabledRules: Set<ToolID>) {
        settingsStore.save(idleMinutes: idleMinutes, protectedTools: protectedTools, disabledRules: disabledRules)
        settings = settingsStore.current()
        processes = nil
        processScanFailed = false
        startPolling()
    }

    private func startPolling() {
        polling?.cancel()
        let interval: Duration = .seconds(panelVisible ? 3 : 30)
        let guardian = guardian
        polling = Task { [weak self] in
            let reader = MemoryReader()
            while let settings = self?.settings, !Task.isCancelled {
                do {
                    let stats = try await reader.read()
                    guard !Task.isCancelled else { return }
                    self?.record(stats)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.failed = true
                    self?.current = nil
                }
                do {
                    let rows = try await guardian.scan(settings: settings)
                    guard !Task.isCancelled else { return }
                    self?.processes = rows
                    self?.processScanFailed = false
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.processes = nil
                    self?.processScanFailed = true
                }
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }

    private func record(_ stats: MemoryStats) {
        current = stats
        failed = false
        let elapsed = started.duration(to: ContinuousClock().now) / .seconds(1)
        samples.append(Sample(id: elapsed, usedBytes: stats.usedBytes))
        let cutoff = elapsed - 15 * 60
        samples.removeAll { $0.id < cutoff }
        if samples.count > 301 { samples.removeFirst(samples.count - 301) }
    }
}

struct MemoryStatusView: View {
    let monitor: UnswapMonitor

    var body: some View {
        if let stats = monitor.current {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Memory usage").font(.subheadline)
                    Spacer()
                    Label(stats.pressure.title, systemImage: "circle.fill")
                        .foregroundStyle(Color(nsColor: stats.pressure.color))
                        .font(.subheadline.weight(.semibold))
                        .accessibilityLabel(Text("Memory pressure") + Text(" ") + Text(stats.pressure.title))
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bytes(stats.usedBytes)).font(.title2.weight(.semibold))
                    Text("of \(bytes(stats.totalBytes))").foregroundStyle(.secondary)
                }
                .monospacedDigit()
                if monitor.samples.count > 1 {
                    Chart(monitor.samples) { sample in
                        LineMark(x: .value("Time", sample.id), y: .value("Memory usage", Double(sample.usedBytes)))
                            .foregroundStyle(Color(nsColor: stats.pressure.color))
                    }
                    .chartYScale(domain: 0...Double(max(stats.totalBytes, 1)))
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .frame(height: 44)
                    .accessibilityLabel("Memory usage over recent samples")
                }
                LabeledContent("Swap used", value: bytes(stats.swapUsedBytes))
                    .monospacedDigit()
            }
        } else if monitor.failed {
            Label("Memory information is unavailable", systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        } else {
            ProgressView("Reading memory…").controlSize(.small)
        }
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }
}

struct MemoryMenuLabel: View {
    let pressure: MemoryStats.Pressure?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let pressure,
           let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [pressure.color(forDark: colorScheme == .dark)])) {
            Label {
                Text("Unswap")
            } icon: {
                Image(nsImage: image).renderingMode(.original)
            }
            .accessibilityLabel(Text("Unswap") + Text(" ") + Text(pressure.title))
        } else {
            Label("Unswap", systemImage: "circle.dotted")
        }
    }
}

private extension MemoryStats.Pressure {
    var title: LocalizedStringKey {
        switch self {
        case .normal: "Room available"
        case .warning: "Under some pressure"
        case .critical: "Under heavy pressure"
        }
    }

    var color: NSColor {
        NSColor(name: nil) { appearance in
            self.color(forDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        }
    }

    func color(forDark dark: Bool) -> NSColor {
        switch (self, dark) {
        case (.normal, true): NSColor(srgbRed: 0.47, green: 0.89, blue: 0.65, alpha: 1)
        case (.warning, true): NSColor(srgbRed: 0.96, green: 0.84, blue: 0.42, alpha: 1)
        case (.critical, true): NSColor(srgbRed: 1, green: 0.59, blue: 0.58, alpha: 1)
        case (.normal, false): NSColor(srgbRed: 0.09, green: 0.40, blue: 0.24, alpha: 1)
        case (.warning, false): NSColor(srgbRed: 0.47, green: 0.33, blue: 0, alpha: 1)
        case (.critical, false): NSColor(srgbRed: 0.62, green: 0.17, blue: 0.20, alpha: 1)
        }
    }
}

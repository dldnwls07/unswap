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
                        Text(bytes(stats.usedBytes))
                            .font(.title2.weight(.semibold))
                            .rollingNumber(value: stats.usedBytes)
                        Text("of \(bytes(stats.totalBytes))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                    if monitor.samples.count > 1 { chart(for: stats) }
                    if let breakdown = stats.breakdown, stats.totalBytes > 0 {
                        MemoryBreakdownView(breakdown: breakdown, totalBytes: stats.totalBytes)
                    }
                    HStack {
                        Text("Swap used")
                        Spacer()
                        Text(verbatim: bytes(stats.swapUsedBytes)).rollingNumber(value: stats.swapUsedBytes)
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)
                }
            } else if monitor.failed {
                Label("Memory information is unavailable", systemImage: "exclamationmark.circle")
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
                        .rollingNumber(value: percent)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pressureAccessibilityLabel(for: stats))
        }
    }

    private func pressureAccessibilityLabel(for stats: MemoryStats) -> Text {
        if let percent = stats.pressurePercent {
            Text("Memory pressure") + Text(" ") + Text(stats.pressure.title) + Text(verbatim: ", \(percent)%")
        } else {
            Text("Memory pressure") + Text(" ") + Text(stats.pressure.title)
        }
    }

    private func chart(for stats: MemoryStats) -> some View {
        let accent = Color(nsColor: stats.pressure.color)
        let shape = UnswapTokens.Shape.card(UnswapTokens.Radius.chart)
        return VStack(alignment: .trailing, spacing: 3) {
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
            Text("Last 15 min").font(.caption2).foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory usage over the last 15 minutes")
        .accessibilityValue(Text("\(bytes(stats.usedBytes)) of \(bytes(stats.totalBytes))"))
    }

    private static func xDomain(for samples: [UnswapMonitor.Sample]) -> ClosedRange<Double> {
        guard let first = samples.first?.id, let last = samples.last?.id else { return 0...1 }
        return first...max(last, first + 1)
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }
}

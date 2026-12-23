import AppKit
import SwiftUI
import UnswapCore

struct MemoryBreakdownBar: View {
    struct Segment: Identifiable {
        let id: String
        let color: Color
        let bytes: UInt64
    }

    let breakdown: MemoryStats.Breakdown
    let totalBytes: UInt64
    var height: CGFloat = 7

    var body: some View {
        let segments = [
            Segment(id: "app", color: UnswapTokens.MemoryPalette.appMemory, bytes: breakdown.appBytes),
            Segment(id: "wired", color: UnswapTokens.MemoryPalette.wiredMemory, bytes: breakdown.wiredBytes),
            Segment(
                id: "compressed", color: UnswapTokens.MemoryPalette.compressedMemory, bytes: breakdown.compressedBytes
            ),
            Segment(id: "available", color: UnswapTokens.MemoryPalette.availableMemory, bytes: breakdown.availableBytes)
        ]
        let effectiveTotal = max(totalBytes, segments.reduce(UInt64(0)) { $0 &+ $1.bytes })
        GeometryReader { geometry in
            Group {
                if effectiveTotal > 0, geometry.size.width > 0 {
                    // The gap separates neighbours whose colors differ in hue but barely in lightness.
                    let gap: CGFloat = 1
                    let barWidth = geometry.size.width - gap * CGFloat(segments.count - 1)
                    HStack(spacing: gap) {
                        ForEach(segments) { segment in
                            Rectangle()
                                .fill(segment.color)
                                .frame(
                                    width: segmentWidth(
                                        segment.bytes, total: effectiveTotal, width: barWidth
                                    )
                                )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Capsule().fill(.secondary.opacity(0.25))
                }
            }
            .background(.quaternary.opacity(0.45), in: .capsule)
            .clipShape(.capsule)
            .overlay(Capsule().strokeBorder(.primary.opacity(0.14), lineWidth: 0.5))
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private func segmentWidth(_ bytes: UInt64, total: UInt64, width: CGFloat) -> CGFloat {
        guard total > 0, width > 0 else { return 0 }
        let scaled = width * (Double(bytes) / Double(total))
        return scaled.isFinite ? max(0, scaled) : 0
    }
}

struct MemorySparklineView: View {
    let samples: [UnswapMonitor.Sample]
    let totalBytes: UInt64
    let currentUsedBytes: UInt64
    let accent: Color
    var chartHeight: CGFloat = 72
    @State private var hoveredIndex: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = UnswapTokens.Shape.card(UnswapTokens.Radius.chart)
        let activeSample = hoveredIndex.flatMap { samples.indices.contains($0) ? samples[$0] : nil }
        return VStack(alignment: .trailing, spacing: 3) {
            if samples.count > 1 {
                GeometryReader { proxy in
                    sparklineCanvas
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                hoveredIndex = nearestIndex(at: location.x, width: proxy.size.width)
                            case .ended:
                                hoveredIndex = nil
                            }
                        }
                }
                .frame(maxWidth: .infinity).frame(height: chartHeight)
                .background(.quaternary.opacity(0.22), in: shape).clipShape(shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            } else {
                Text("Collecting samples…")
                    .font(.caption).foregroundStyle(UnswapTokens.secondaryText)
                    .frame(maxWidth: .infinity).frame(height: chartHeight)
                    .background(.quaternary.opacity(0.16), in: shape)
                    .overlay(shape.strokeBorder(.primary.opacity(0.06), lineWidth: 0.5))
            }
            captionText(for: activeSample)
                .font(.caption2).foregroundStyle(UnswapTokens.secondaryText)
                .monospacedDigit()
                .animation(UnswapMotion.hover(reduceMotion: reduceMotion), value: hoveredIndex)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory usage over the last 15 minutes")
        .accessibilityValue(
            samples.count > 1
                ? Text("\(guardianBytes(currentUsedBytes)) of \(guardianBytes(totalBytes))")
                : Text("Collecting samples…")
        )
        .onDisappear { hoveredIndex = nil }
        .onChange(of: samples.count <= 1) { _, tooFew in
            if tooFew { hoveredIndex = nil }
        }
    }

    private var sparklineCanvas: some View {
        Canvas { context, size in
            guard samples.count > 1, size.width > 8, size.height > 8 else { return }
            let plotRect = CGRect(x: 2, y: 6, width: size.width - 8, height: size.height - 10)
            for fraction in [0.25, 0.5, 0.75] {
                let gridY = plotRect.minY + plotRect.height * fraction
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: gridY))
                grid.addLine(to: CGPoint(x: size.width, y: gridY))
                context.stroke(grid, with: .color(.primary.opacity(0.05)), lineWidth: 0.5)
            }
            let points = plotPoints(in: plotRect)
            let curvePath = linePath(through: points)
            if let first = points.first, let last = points.last {
                var areaPath = curvePath
                areaPath.addLine(to: CGPoint(x: last.x, y: size.height))
                areaPath.addLine(to: CGPoint(x: first.x, y: size.height))
                areaPath.closeSubpath()
                let gradient = Gradient(colors: [accent.opacity(0.24), accent.opacity(0.02)])
                context.fill(areaPath, with: .linearGradient(
                    gradient, startPoint: CGPoint(x: 0, y: plotRect.minY), endPoint: CGPoint(x: 0, y: size.height)
                ))
            }
            context.stroke(
                curvePath, with: .color(accent),
                style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
            )
            let focusIndex = hoveredIndex.flatMap { points.indices.contains($0) ? $0 : nil }
            let dotPoint = points[focusIndex ?? (points.count - 1)]
            if focusIndex != nil {
                var crosshair = Path()
                crosshair.move(to: CGPoint(x: dotPoint.x, y: 0))
                crosshair.addLine(to: CGPoint(x: dotPoint.x, y: size.height))
                context.stroke(crosshair, with: .color(.primary.opacity(0.18)), lineWidth: 1)
            }
            let halo = CGRect(x: dotPoint.x - 5.5, y: dotPoint.y - 5.5, width: 11, height: 11)
            let dot = CGRect(x: dotPoint.x - 2.5, y: dotPoint.y - 2.5, width: 5, height: 5)
            context.fill(Path(ellipseIn: halo), with: .color(accent.opacity(0.22)))
            context.fill(Path(ellipseIn: dot), with: .color(accent))
        }
    }

    private func plotPoints(in rect: CGRect) -> [CGPoint] {
        guard let firstID = samples.first?.id, let lastID = samples.last?.id else { return [] }
        let spanX = max(lastID - firstID, 1)
        let maxY = Double(max(totalBytes, 1))
        return samples.map { sample in
            let xRatio = (sample.id - firstID) / spanX
            let yRatio = min(max(Double(sample.usedBytes) / maxY, 0), 1)
            return CGPoint(x: rect.minX + rect.width * xRatio, y: rect.maxY - rect.height * yRatio)
        }
    }

    private func linePath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        return path
    }

    private func nearestIndex(at locationX: CGFloat, width: CGFloat) -> Int? {
        guard samples.count > 1, width > 8, let firstID = samples.first?.id, let lastID = samples.last?.id else {
            return nil
        }
        let usable = width - 8
        let ratio = min(max((locationX - 2) / usable, 0), 1)
        let targetID = firstID + Double(ratio) * max(lastID - firstID, 1)
        var best = 0
        var bestDist = Double.infinity
        for (idx, sample) in samples.enumerated() {
            let dist = abs(sample.id - targetID)
            if dist < bestDist { bestDist = dist; best = idx }
        }
        return best
    }

    private func captionText(for sample: UnswapMonitor.Sample?) -> Text {
        guard let sample, let latest = samples.last else { return Text("Last 15 min") }
        let bytes = guardianBytes(sample.usedBytes)
        let age = max(0, latest.id - sample.id)
        if age < 30 { return Text("\(bytes) · now") }
        return Text("\(bytes) · \(max(1, Int((age / 60).rounded())))m ago")
    }
}

struct MemoryBreakdownView: View {
    private struct Segment: Identifiable {
        let id: String
        let title: Text
        let color: Color
        let bytes: UInt64
    }

    let breakdown: MemoryStats.Breakdown
    let totalBytes: UInt64

    var body: some View {
        let segments = [
            Segment(
                id: "app", title: Text("App memory"),
                color: UnswapTokens.MemoryPalette.appMemory, bytes: breakdown.appBytes
            ),
            Segment(
                id: "wired", title: Text("Wired memory"),
                color: UnswapTokens.MemoryPalette.wiredMemory, bytes: breakdown.wiredBytes
            ),
            Segment(
                id: "compressed", title: Text("Compressed memory"),
                color: UnswapTokens.MemoryPalette.compressedMemory, bytes: breakdown.compressedBytes
            ),
            Segment(
                id: "available", title: Text("Available memory"),
                color: UnswapTokens.MemoryPalette.availableMemory, bytes: breakdown.availableBytes
            )
        ]
        let effectiveTotal = max(totalBytes, segments.reduce(UInt64(0)) { $0 &+ $1.bytes })
        VStack(spacing: 5) {
            MemoryBreakdownBar(breakdown: breakdown, totalBytes: totalBytes, height: 7)
                .padding(.bottom, 3)
            ForEach(segments) { segment in
                if effectiveTotal > 0 {
                    let percent = Int((Double(segment.bytes) / Double(effectiveTotal) * 100).rounded())
                    legendRow(for: segment).accessibilityValue(Text(verbatim: "\(percent)%"))
                } else {
                    legendRow(for: segment)
                }
            }
        }
        .font(.subheadline)
    }

    private func legendRow(for segment: Segment) -> some View {
        HStack {
            Label {
                segment.title
            } icon: {
                Circle().fill(segment.color)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.14), lineWidth: 0.5))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
            Spacer()
            Text(guardianBytes(segment.bytes)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

struct MemoryMenuLabel: View {
    private struct DotKey: Hashable {
        let pressure: MemoryStats.Pressure
        let dark: Bool
    }

    let pressure: MemoryStats.Pressure?
    let pressurePercent: Int?
    var isPaused = false
    /// Coexisting with other monitors: a plain template icon while pressure is normal.
    var quietWhenNormal = false
    @Environment(\.colorScheme) private var colorScheme

    private static let cachedDots: [DotKey: NSImage] = {
        var cache: [DotKey: NSImage] = [:]
        for pressure in [MemoryStats.Pressure.normal, .warning, .critical] {
            for dark in [false, true] {
                let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
                    .applying(.init(paletteColors: [pressure.color(forDark: dark)]))
                if let image = NSImage(systemSymbolName: pressure.symbolName, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) {
                    cache[DotKey(pressure: pressure, dark: dark)] = image
                }
            }
        }
        return cache
    }()

    var body: some View {
        Group {
            if let pressure, quietWhenNormal, pressure == .normal {
                Image(systemName: "memorychip")
                    .accessibilityLabel(menuAccessibilityLabel(for: pressure))
            } else if let pressure, let image = statusDotImage(for: pressure) {
                Label {
                    if let pressurePercent {
                        Text(verbatim: "\(pressurePercent)%").monospacedDigit()
                    } else {
                        Text("Unswap")
                    }
                } icon: {
                    Image(nsImage: image).renderingMode(.original)
                }
                .accessibilityLabel(menuAccessibilityLabel(for: pressure))
            } else {
                Label("Unswap", systemImage: "memorychip")
                    .accessibilityLabel(isPaused ? Text("Unswap, scanning paused") : Text("Unswap"))
            }
        }
        .help(pressure.map(menuAccessibilityLabel) ?? (isPaused ? Text("Unswap, scanning paused") : Text("Unswap")))
    }

    private func statusDotImage(for pressure: MemoryStats.Pressure) -> NSImage? {
        Self.cachedDots[DotKey(pressure: pressure, dark: colorScheme == .dark)]
    }

    private func menuAccessibilityLabel(for pressure: MemoryStats.Pressure) -> Text {
        let titleText = String(localized: pressure.titleResource)
        if isPaused {
            if let pressurePercent {
                return Text("Unswap, scanning paused, memory pressure \(titleText), \(pressurePercent)%")
            }
            return Text("Unswap, scanning paused, \(titleText)")
        }
        if let pressurePercent {
            return Text("Unswap, memory pressure \(titleText), \(pressurePercent)%")
        }
        return Text("Unswap, \(titleText)")
    }
}

extension MemoryStats.Pressure {
    var titleResource: LocalizedStringResource {
        switch self {
        case .normal: "Room available"
        case .warning: "Under some pressure"
        case .critical: "Under heavy pressure"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .normal: "Room available"
        case .warning: "Under some pressure"
        case .critical: "Under heavy pressure"
        }
    }

    var tone: UnswapTone {
        switch self {
        case .normal: .safe
        case .warning: .caution
        case .critical: .critical
        }
    }

    private static let normalColor = NSColor(name: nil) { appearance in
        MemoryStats.Pressure.normal.color(forDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }
    private static let warningColor = NSColor(name: nil) { appearance in
        MemoryStats.Pressure.warning.color(forDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }
    private static let criticalColor = NSColor(name: nil) { appearance in
        MemoryStats.Pressure.critical.color(forDark: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
    }

    var color: NSColor {
        switch self {
        case .normal: Self.normalColor
        case .warning: Self.warningColor
        case .critical: Self.criticalColor
        }
    }

    func color(forDark dark: Bool) -> NSColor {
        UnswapTokens.MemoryPalette.pressureNSColor(for: self, dark: dark)
    }
}

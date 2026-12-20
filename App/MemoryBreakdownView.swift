import AppKit
import SwiftUI
import UnswapCore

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
            Segment(id: "app", title: Text("App memory"), color: .cyan, bytes: breakdown.appBytes),
            Segment(id: "wired", title: Text("Wired memory"), color: .orange, bytes: breakdown.wiredBytes),
            Segment(
                id: "compressed", title: Text("Compressed memory"), color: .purple, bytes: breakdown.compressedBytes
            ),
            Segment(
                id: "available", title: Text("Available memory"),
                color: UnswapTokens.MemoryPalette.availableMemory, bytes: breakdown.availableBytes
            )
        ]
        let segmentTotal = segments.reduce(UInt64(0)) { $0 &+ $1.bytes }
        let effectiveTotal = max(totalBytes, segmentTotal)

        VStack(spacing: 5) {
            GeometryReader { geometry in
                barContent(segments: segments, total: effectiveTotal, width: geometry.size.width)
            }
            .frame(height: 7)
            .padding(.bottom, 3)
            .accessibilityHidden(true)

            ForEach(segments) { segment in
                if effectiveTotal > 0 {
                    let percent = Int((Double(segment.bytes) / Double(effectiveTotal) * 100).rounded())
                    legendRow(for: segment)
                        .accessibilityValue(Text(verbatim: "\(percent)%"))
                } else {
                    legendRow(for: segment)
                }
            }
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private func barContent(segments: [Segment], total: UInt64, width: CGFloat) -> some View {
        Group {
            if total > 0, width > 0 {
                HStack(spacing: 0) {
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: segmentWidth(bytes: segment.bytes, total: total, width: width))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .motionSpringAnimation(value: breakdown)
            } else {
                Capsule()
                    .fill(.secondary.opacity(0.25))
            }
        }
        .background(.quaternary.opacity(0.45), in: .capsule)
        .clipShape(.capsule)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.14), lineWidth: 0.5))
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
            Text(guardianBytes(segment.bytes)).rollingNumber(value: segment.bytes)
        }
        .accessibilityElement(children: .combine)
    }

    private func segmentWidth(bytes: UInt64, total: UInt64, width: CGFloat) -> CGFloat {
        guard total > 0, width > 0 else { return 0 }
        let scaled = width * (Double(bytes) / Double(total))
        return scaled.isFinite ? max(0, scaled) : 0
    }
}

struct MemoryMenuLabel: View {
    let pressure: MemoryStats.Pressure?
    let pressurePercent: Int?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let pressure, let image = statusDotImage(for: pressure) {
            Label {
                if let pressurePercent {
                    Text(verbatim: "\(pressurePercent)%").rollingNumber(value: pressurePercent)
                } else {
                    Text("Unswap")
                }
            } icon: {
                Image(nsImage: image).renderingMode(.original)
            }
            .accessibilityLabel(menuAccessibilityLabel(for: pressure))
        } else {
            Label("Unswap", systemImage: "memorychip")
        }
    }

    private func statusDotImage(for pressure: MemoryStats.Pressure) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
            .applying(.init(paletteColors: [pressure.color(forDark: colorScheme == .dark)]))
        return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    private func menuAccessibilityLabel(for pressure: MemoryStats.Pressure) -> Text {
        if let pressurePercent {
            Text("Unswap") + Text(verbatim: ", ") + Text("Memory pressure") + Text(" ") + Text(pressure.title)
                + Text(verbatim: ", \(pressurePercent)%")
        } else {
            Text("Unswap") + Text(" ") + Text(pressure.title)
        }
    }
}

extension MemoryStats.Pressure {
    var title: LocalizedStringKey {
        switch self {
        case .normal: "Room available"
        case .warning: "Under some pressure"
        case .critical: "Under heavy pressure"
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

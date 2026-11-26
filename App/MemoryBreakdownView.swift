import AppKit
import SwiftUI
import UnswapCore

struct MemoryBreakdownView: View {
    private struct Segment {
        let title: Text
        let color: Color
        let bytes: UInt64
    }

    private static let availableColor = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(white: 0.48, alpha: 1) : NSColor(white: 0.56, alpha: 1)
    })

    let breakdown: MemoryStats.Breakdown
    let totalBytes: UInt64

    var body: some View {
        let segments = [
            Segment(title: Text("App memory"), color: .cyan, bytes: breakdown.appBytes),
            Segment(title: Text("Wired memory"), color: .orange, bytes: breakdown.wiredBytes),
            Segment(title: Text("Compressed memory"), color: .purple, bytes: breakdown.compressedBytes),
            Segment(title: Text("Available memory"), color: Self.availableColor, bytes: breakdown.availableBytes)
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

            ForEach(segments.indices, id: \.self) { index in
                let segment = segments[index]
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
                    ForEach(segments.indices, id: \.self) { index in
                        let segment = segments[index]
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: segmentWidth(bytes: segment.bytes, total: total, width: width))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
            Text(guardianBytes(segment.bytes)).monospacedDigit()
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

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
    private struct DotKey: Hashable {
        let pressure: MemoryStats.Pressure
        let dark: Bool
    }

    let pressure: MemoryStats.Pressure?
    let pressurePercent: Int?
    var isPaused = false
    @Environment(\.colorScheme) private var colorScheme

    private static let cachedDots: [DotKey: NSImage] = {
        var cache: [DotKey: NSImage] = [:]
        for pressure in [MemoryStats.Pressure.normal, .warning, .critical] {
            for dark in [false, true] {
                let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .regular)
                    .applying(.init(paletteColors: [pressure.color(forDark: dark)]))
                if let image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) {
                    cache[DotKey(pressure: pressure, dark: dark)] = image
                }
            }
        }
        return cache
    }()

    var body: some View {
        Group {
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
                    .accessibilityLabel(isPaused ? Text("Unswap, scanning paused") : Text("Unswap"))
            }
        }
        .help(menuHelpText)
    }

    private var menuHelpText: LocalizedStringKey {
        if isPaused {
            return "Unswap — scanning paused"
        }
        if let pressurePercent {
            return "Unswap — memory pressure \(pressurePercent)%"
        }
        return "Unswap — memory pressure"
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

/// Reports the visible height of the hosting window's screen so popovers size to the display they open on.
struct WindowScreenObserver: NSViewRepresentable {
    let onScreenHeightChange: (CGFloat?) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onScreenHeightChange = onScreenHeightChange
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onScreenHeightChange = onScreenHeightChange
        nsView.reportScreen()
    }

    final class ObserverView: NSView {
        var onScreenHeightChange: ((CGFloat?) -> Void)?
        private weak var observedWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if observedWindow !== window {
                if let observedWindow {
                    NotificationCenter.default.removeObserver(
                        self,
                        name: NSWindow.didChangeScreenNotification,
                        object: observedWindow
                    )
                }
                observedWindow = window
                if let window {
                    NotificationCenter.default.addObserver(
                        self,
                        selector: #selector(handleScreenChange(_:)),
                        name: NSWindow.didChangeScreenNotification,
                        object: window
                    )
                }
            }
            reportScreen()
        }

        @objc private func handleScreenChange(_ notification: Notification) {
            reportScreen()
        }

        func reportScreen() {
            guard let window else { return }
            let height = window.screen?.visibleFrame.height
            DispatchQueue.main.async { [weak self] in
                guard let self, self.window != nil else { return }
                self.onScreenHeightChange?(height)
            }
        }
    }
}

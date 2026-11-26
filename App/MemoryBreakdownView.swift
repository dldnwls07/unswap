import SwiftUI
import UnswapCore

struct MemoryBreakdownView: View {
    private struct Segment {
        let title: Text
        let color: Color
        let bytes: UInt64
    }

    let breakdown: MemoryStats.Breakdown
    let totalBytes: UInt64

    var body: some View {
        let segments = [
            Segment(title: Text("App memory"), color: .cyan, bytes: breakdown.appBytes),
            Segment(title: Text("Wired memory"), color: .orange, bytes: breakdown.wiredBytes),
            Segment(title: Text("Compressed memory"), color: .purple, bytes: breakdown.compressedBytes),
            Segment(title: Text("Available memory"), color: .secondary.opacity(0.4), bytes: breakdown.availableBytes)
        ]

        VStack(spacing: 5) {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    ForEach(segments.indices, id: \.self) { index in
                        let segment = segments[index]
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: geometry.size.width * (Double(segment.bytes) / Double(totalBytes)))
                    }
                }
                .clipShape(.capsule)
            }
            .frame(height: 7)
            .padding(.bottom, 3)
            .accessibilityHidden(true)

            ForEach(segments.indices, id: \.self) { index in
                let segment = segments[index]
                HStack {
                    Label {
                        segment.title
                    } icon: {
                        Circle().fill(segment.color)
                            .frame(width: 7, height: 7)
                            .accessibilityHidden(true)
                    }
                    Spacer()
                    Text(guardianBytes(segment.bytes)).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline)
    }
}

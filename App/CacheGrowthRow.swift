import SwiftUI
import UnswapCore

/// How much a cache grew over recent scans (Core's `CacheGrowth`); hidden until there is a day of history.
struct CacheGrowthRow: View {
    let growth: CacheGrowth?

    var body: some View {
        if let growth {
            VStack(alignment: .leading, spacing: 2) {
                LabeledContent("Change over ^[\(growth.days) day](inflect: true)") {
                    Text(verbatim: changeText(growth.deltaBytes))
                        .monospacedDigit()
                        .foregroundStyle(growth.isFast ? UnswapTone.caution.color : .secondary)
                }
                if growth.isFast {
                    let perDay = cacheBytes(UInt64(growth.bytesPerDay))
                    Text("Growing fast, about \(perDay) a day. Check which tool writes here.")
                        .font(.caption)
                        .foregroundStyle(UnswapTone.caution.color)
                }
            }
        }
    }

    private func changeText(_ delta: Int64) -> String {
        if delta == 0 { return "±0" }
        return (delta > 0 ? "+" : "−") + cacheBytes(delta.magnitude)
    }
}

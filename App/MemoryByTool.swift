import SwiftUI
import UnswapCore

/// Memory page: which development tools hold memory now (Core's `MemoryAttribution`), and how much of it
/// could be cleaned. It only explains; cleaning stays on the Processes page.
struct MemoryByToolSection: View {
    let monitor: UnswapMonitor
    let onShowProcesses: () -> Void

    private var items: [MemoryAttribution.Item] {
        (monitor.processes ?? []).map {
            .init(tool: $0.match.tool, bytes: $0.memoryBytes, processCount: $0.processCount, ready: $0.ready,
                  launcher: $0.leftBehind?.launcher)
        }
    }

    var body: some View {
        let items = items
        let shares = MemoryAttribution.shares(items)
        if monitor.processes != nil {
            Section {
                if shares.isEmpty {
                    Text("No development processes are holding memory right now.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shares, id: \.tool) { row($0) }
                    Button("Review processes", action: onShowProcesses)
                        .buttonStyle(.link)
                }
            } header: {
                Text("Development processes using memory")
            } footer: {
                if let used = monitor.current?.usedBytes, !shares.isEmpty {
                    let held = shares.reduce(UInt64(0)) { $0 &+ $1.bytes }
                    Text("""
                    Together \(guardianBytes(held)) of the \(guardianBytes(used)) in use. \
                    Unswap only counts development processes it recognizes.
                    """)
                }
            }
            LeftoversSection(shares: MemoryAttribution.leftovers(items))
        }
    }

    private func row(_ share: ToolMemoryShare) -> some View {
        HStack(spacing: 8) {
            Text(share.tool.displayName).fontWeight(.medium)
            Text("^[\(share.processCount) process](inflect: true)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if share.readyBytes > 0 {
                StatusPill("\(guardianBytes(share.readyBytes)) ready to clean", tone: .safe, compact: true)
            }
            Text(verbatim: guardianBytes(share.bytes)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

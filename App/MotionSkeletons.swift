import SwiftUI

/// Calm Core Animation opacity placeholder used while initial scans populate views.
struct SkeletonBlock: View {
    var width: CGFloat?
    let height: CGFloat
    var cornerRadius: CGFloat = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        UnswapTokens.Shape.card(cornerRadius)
            .fill(.quaternary)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .opacity(reduceMotion ? 0.45 : (dimmed ? 0.30 : 0.72))
            .accessibilityHidden(true)
            .onAppear { syncPulse(reduceMotion: reduceMotion) }
            .onChange(of: reduceMotion) { _, reduced in syncPulse(reduceMotion: reduced) }
    }

    private func syncPulse(reduceMotion: Bool) {
        if reduceMotion {
            withAnimation(.none) { dimmed = false }
        } else {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                dimmed = true
            }
        }
    }
}

/// Mirrors `MemoryStatusView` layout during initial memory polling.
struct MemoryStatusSkeleton: View {
    var chartHeight: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SkeletonBlock(width: 92, height: 12)
                Spacer()
                SkeletonBlock(width: 112, height: 12)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                SkeletonBlock(width: 84, height: 22, cornerRadius: 5)
                SkeletonBlock(width: 68, height: 13)
            }
            SkeletonBlock(height: chartHeight, cornerRadius: 6)
            SkeletonBlock(height: 7, cornerRadius: 4)
                .padding(.bottom, 3)
            ForEach(0..<4, id: \.self) { index in
                HStack {
                    SkeletonBlock(width: 100 + CGFloat((index % 2) * 24), height: 11)
                    Spacer()
                    SkeletonBlock(width: 48, height: 11)
                }
            }
            HStack {
                SkeletonBlock(width: 72, height: 11)
                Spacer()
                SkeletonBlock(width: 52, height: 11)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reading memory…")
    }
}

/// Mirrors `GuardianProcessRow` layout for menu bar and full process list loading states.
struct ProcessListSkeleton: View {
    var compact = false

    private var rowCount: Int { compact ? 3 : 5 }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            ForEach(0..<rowCount, id: \.self) { index in
                HStack(spacing: 10) {
                    SkeletonBlock(width: 18, height: 18, cornerRadius: 4)
                    VStack(alignment: .leading, spacing: 4) {
                        SkeletonBlock(width: compact ? 120 + CGFloat((index % 2) * 28) : 168, height: 12)
                        SkeletonBlock(width: compact ? 88 : 132, height: 10)
                    }
                    Spacer(minLength: 8)
                    SkeletonBlock(width: 52, height: 12)
                }
                .padding(.horizontal, compact ? 0 : 14)
            }
        }
        .padding(.vertical, compact ? 4 : 12)
        .frame(maxWidth: .infinity, maxHeight: compact ? nil : .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scanning development processes…")
    }
}

/// Mirrors `CachesView` summary header and rows during initial disk cache scanning.
struct CacheListSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                SkeletonBlock(width: 240, height: 13)
                SkeletonBlock(width: 310, height: 10)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                ForEach(0..<5, id: \.self) { index in
                    HStack(spacing: 10) {
                        SkeletonBlock(width: 18, height: 18, cornerRadius: 4)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                SkeletonBlock(width: 136 + CGFloat((index % 3) * 24), height: 12)
                                Spacer(minLength: 8)
                                SkeletonBlock(width: 56, height: 12)
                            }
                            SkeletonBlock(width: 180, height: 10)
                            SkeletonBlock(width: 240, height: 9)
                        }
                    }
                }
            }
            .padding(14)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scanning developer caches…")
    }
}

/// Compact inline placeholder used in Dashboard rows while initial scans finish.
struct DashboardValueSkeleton: View {
    var width: CGFloat = 110
    let label: LocalizedStringKey

    var body: some View {
        SkeletonBlock(width: width, height: 12, cornerRadius: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }
}

struct GuardianEmptyState: View {
    let failed: Bool
    let loaded: Bool
    var compact = false

    var body: some View {
        if failed {
            Label("Process information is unavailable", systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        } else if loaded {
            Text("No supported development processes found").foregroundStyle(.secondary)
        } else {
            ProcessListSkeleton(compact: compact)
        }
    }
}

/// Shown while SIGTERM and its grace period run; a batch can take up to 15 s.
struct StoppingIndicator: View {
    var body: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text("Cleaning…")
        }
        .foregroundStyle(.secondary)
    }
}

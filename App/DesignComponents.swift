import SwiftUI

/// Compact capsule badge displaying a semantic status tone.
struct StatusPill: View {
    let title: LocalizedStringKey
    var systemImage: String?
    let tone: UnswapTone
    var compact = true

    init(
        _ title: LocalizedStringKey,
        systemImage: String? = nil,
        tone: UnswapTone,
        compact: Bool = true
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tone = tone
        self.compact = compact
    }

    var body: some View {
        pillContent
            .font(compact ? .caption2.weight(.medium) : .caption.weight(.medium))
            .foregroundStyle(tone.color)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, compact ? 6 : 7)
            .padding(.vertical, compact ? 1 : 2)
            .background(tone.badgeFill, in: Capsule())
    }

    @ViewBuilder
    private var pillContent: some View {
        if let systemImage {
            Label(title, systemImage: systemImage)
                .morphSymbol()
        } else {
            Text(title)
        }
    }
}

/// Calm, bordered callout surface used for inspector safety verdicts.
struct VerdictCallout<Content: View>: View {
    let tone: UnswapTone
    var accessibilityID: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        let card = VStack(alignment: .leading, spacing: UnswapTokens.Spacing.small) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UnswapTokens.Spacing.row)
        .background(tone.calloutFill, in: UnswapTokens.Shape.card())
        .overlay(UnswapTokens.Shape.card().strokeBorder(tone.borderTint, lineWidth: 0.5))

        if let accessibilityID {
            card.accessibilityIdentifier(accessibilityID)
        } else {
            card
        }
    }
}

extension View {
    /// Applies a calm, non-glass tinted surface for inline banners inside panels and popovers.
    func calmSurface(
        tone: UnswapTone = .neutral,
        cornerRadius: CGFloat = UnswapTokens.Radius.card
    ) -> some View {
        let shape = UnswapTokens.Shape.card(cornerRadius)
        return background(tone.calloutFill, in: shape)
            .overlay(shape.strokeBorder(tone.borderTint, lineWidth: 0.5))
    }

    /// Applies macOS 26+ Liquid Glass button styling for secondary control actions (macOS 15: bordered).
    @ViewBuilder
    func unswapControlButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// Applies macOS 26+ prominent Liquid Glass styling for primary confirmation actions (macOS 15: borderedProminent).
    @ViewBuilder
    func unswapProminentButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}

/// Groups compact toolbar/header controls in a macOS 26+ Liquid Glass capsule; plain row on macOS 15.
struct GlassControlGroup<Content: View>: View {
    var spacing: CGFloat = UnswapTokens.Spacing.row
    var horizontalPadding: CGFloat = UnswapTokens.Spacing.row
    var verticalPadding: CGFloat = UnswapTokens.Spacing.tight
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            HStack(spacing: spacing) {
                content()
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .glassEffect(.regular, in: Capsule())
        } else {
            HStack(spacing: spacing) {
                content()
            }
        }
    }
}

/// Sidebar footer bar using a floating Liquid Glass capsule on macOS 26+ and a divider bar on macOS 15.
struct SidebarFooterBar<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassControlGroup(spacing: 14, horizontalPadding: 14, verticalPadding: 8) {
                content()
            }
            .buttonStyle(IconControlButtonStyle())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        } else {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 14) {
                    content()
                }
                .buttonStyle(IconControlButtonStyle())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }
}

/// A titled explanation line with a leading symbol, used by the process and cache inspectors.
struct InspectorItem: View {
    let title: LocalizedStringKey
    let detail: Text
    let symbol: String
    let tint: Color

    init(title: LocalizedStringKey, body: Text, symbol: String, tint: Color) {
        self.title = title
        self.detail = body
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 16)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold))
                detail.font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Byte formatting

/// Shared formatters: the class method builds a new `ByteCountFormatter` per call, and 3 s ticks format dozens
/// of values. Main-actor isolated because `ByteCountFormatter` is not `Sendable`.
@MainActor
private enum ByteFormatters {
    static let memory: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        return formatter
    }()

    static let file: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
}

/// Memory sizes: binary units, as Activity Monitor shows them.
@MainActor
func guardianBytes(_ bytes: UInt64) -> String {
    ByteFormatters.memory.string(fromByteCount: Int64(clamping: bytes))
}

/// Disk sizes (caches): decimal units, as Finder shows them.
@MainActor
func cacheBytes(_ bytes: UInt64) -> String {
    ByteFormatters.file.string(fromByteCount: Int64(clamping: bytes))
}

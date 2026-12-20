import SwiftUI

/// Calm, macOS-native motion tokens implementing Unswap's seven motion principles.
enum UnswapMotion {
    static func press(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.12)
    }

    static func hover(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.16)
    }

    static func state(reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.12) : .smooth(duration: 0.24)
    }

    static func spring(reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.12) : .spring(duration: 0.30, bounce: 0.14)
    }

    static func snappySpring(reduceMotion: Bool) -> Animation? {
        reduceMotion ? .easeInOut(duration: 0.12) : .snappy(duration: 0.24, extraBounce: 0.08)
    }

    static func bannerTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: .top).combined(with: .opacity),
            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
        )
    }

    static func actionRevealTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .leading))
    }
}

/// Subtle press-scale feedback for custom buttons while respecting Reduce Motion.
struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        PressScaleBody(configuration: configuration, scale: scale)
    }
}

private struct PressScaleBody: View {
    let configuration: ButtonStyleConfiguration
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(UnswapMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// Hover and press-scale styling for clickable rows and option cards.
struct InteractiveRowButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 8
    var showsHoverBackground = true

    func makeBody(configuration: Configuration) -> some View {
        InteractiveRowBody(
            configuration: configuration,
            cornerRadius: cornerRadius,
            showsHoverBackground: showsHoverBackground
        )
    }
}

private struct InteractiveRowBody: View {
    let configuration: ButtonStyleConfiguration
    let cornerRadius: CGFloat
    let showsHoverBackground: Bool
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .background {
                if showsHoverBackground {
                    UnswapTokens.Shape.card(cornerRadius)
                        .fill(Color.primary.opacity(isHovered ? 0.05 : 0))
                        .animation(UnswapMotion.hover(reduceMotion: reduceMotion), value: isHovered)
                }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.90 : 1)
            .animation(UnswapMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
            .onHover { hovering in isHovered = hovering }
    }
}

/// Compact hover and press-scale styling for borderless toolbar/header icon controls.
struct IconControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconControlBody(configuration: configuration)
    }
}

private struct IconControlBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .padding(3)
            .foregroundStyle(isHovered ? Color.primary : Color.secondary)
            .background {
                UnswapTokens.Shape.card(5)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.90 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(UnswapMotion.hover(reduceMotion: reduceMotion), value: isHovered)
            .animation(UnswapMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
            .onHover { hovering in isHovered = hovering }
    }
}

private struct MotionStateModifier<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(UnswapMotion.state(reduceMotion: reduceMotion), value: value)
    }
}

private struct MotionSpringModifier<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(UnswapMotion.spring(reduceMotion: reduceMotion), value: value)
    }
}

private struct MotionBannerTransitionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(UnswapMotion.bannerTransition(reduceMotion: reduceMotion))
    }
}

private struct MotionActionTransitionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(UnswapMotion.actionRevealTransition(reduceMotion: reduceMotion))
    }
}

private struct MorphSymbolModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
    }
}

private struct RollingIntegerModifier<Number: BinaryInteger>: ViewModifier {
    let value: Number
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value)))
            .animation(UnswapMotion.state(reduceMotion: reduceMotion), value: value)
    }
}

private struct RollingTriggerModifier<Value: Equatable>: ViewModifier {
    let trigger: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(UnswapMotion.state(reduceMotion: reduceMotion), value: trigger)
    }
}

extension View {
    func motionStateAnimation<V: Equatable>(value: V) -> some View {
        modifier(MotionStateModifier(value: value))
    }

    func motionSpringAnimation<V: Equatable>(value: V) -> some View {
        modifier(MotionSpringModifier(value: value))
    }

    func motionBannerTransition() -> some View {
        modifier(MotionBannerTransitionModifier())
    }

    func motionActionTransition() -> some View {
        modifier(MotionActionTransitionModifier())
    }

    func morphSymbol() -> some View {
        modifier(MorphSymbolModifier())
    }

    @ViewBuilder
    func motionMatchedGeometry<ID: Hashable>(id: ID, in namespace: Namespace.ID, reduceMotion: Bool) -> some View {
        if reduceMotion {
            self
        } else {
            matchedGeometryEffect(id: id, in: namespace)
        }
    }

    func rollingNumber<N: BinaryInteger>(value: N) -> some View {
        modifier(RollingIntegerModifier(value: value))
    }

    func rollingNumber<V: Equatable>(trigger: V) -> some View {
        modifier(RollingTriggerModifier(trigger: trigger))
    }
}

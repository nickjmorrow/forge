import SharedUI
import SwiftUI

/// Plate: the app icon's engraved plate. The values live in SharedUI's Forge theme; these names pass through to its roles.
/// Vermilion is the one tint and belongs to things you can act on; brass is kept for records, completion is the green of
/// copper patina, destructive is rose, everything else is oxblood and cream.
public enum Theme {
    private static let shared = SharedTheme.forge

    // Surfaces, darkest to lightest
    public static let background = shared.color(.background)   // screens
    public static let bar = shared.color(.bar)                 // bars and sheets
    public static let card = shared.color(.card)               // grouped content
    public static let field = shared.color(.field)             // inputs and quiet buttons
    public static let raised = shared.color(.raised)           // pressed and selected fills
    public static let line = shared.color(.line)               // separators and outlines

    // Text. `faint` is for decoration and disabled states only, never for reading.
    public static let text = shared.color(.text)
    public static let dim = shared.color(.dim)
    public static let faint = shared.color(.faint)

    public static let accent = shared.color(.accent)
    public static let accentBright = shared.color(.accentBright)
    public static let flameTop = shared.color(.accentBright)
    public static let flameBottom = shared.color(.accent)
    public static let gold = shared.color(.record)             // brass: personal records only
    public static let done = shared.color(.done)
    public static let danger = shared.color(.danger)
    public static let info = shared.color(.info)
}

extension Color {
    /// Kept as aliases so older call sites read the theme.
    static let forge = Theme.accent
    static var cardBackground: Color { Theme.card }
    static var screenBackground: Color { Theme.background }
}

/// Motion: quick and decelerating, never bouncy. With Reduce Motion on, movement becomes a short fade and state changes still read.
extension Animation {
    static let snappyUI = Animation.snappy(duration: 0.28)
    static let settleUI = Animation.smooth(duration: 0.4)
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value
    func body(content: Content) -> some View { content.animation(reduceMotion ? .easeOut(duration: 0.12) : animation, value: value) }
}

private struct AppearTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let edge: Edge
    func body(content: Content) -> some View {
        content.transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: edge).combined(with: .opacity), removal: .opacity.combined(with: .scale(scale: 0.96))))
    }
}

extension View {
    /// Animates changes of `value`, honoring Reduce Motion.
    func motion<Value: Equatable>(_ animation: Animation = .snappyUI, value: Value) -> some View { modifier(MotionModifier(animation: animation, value: value)) }

    /// Rows and bars that arrive from an edge and leave with a fade.
    func appears(from edge: Edge = .bottom) -> some View { modifier(AppearTransition(edge: edge)) }
}

/// The primary action: a lit-vermilion gradient, oxblood label (5.0:1 at the darkest), a 44-pt target.
struct AccentButtonStyle: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.background)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: 44)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(LinearGradient(colors: configuration.isPressed ? [Theme.accentBright, Theme.accent] : [Theme.flameTop, Theme.flameBottom], startPoint: .top, endPoint: .bottom)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// A secondary action: an oxblood fill with a vermilion label.
struct QuietButtonStyle: ButtonStyle {
    var fills = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(configuration.isPressed ? Theme.raised : Theme.field))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// For pills and chips that draw themselves: the press is felt, the look stays the label's own.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// The app's window-level look: dark, vermilion tint, oxblood ground.
    /// SharedUI's Forge theme carries the same colors as `Theme`, so screens on either look the same while they move over.
    func forgeTheme() -> some View { sharedTheme(.forge) }

    /// For a `List` or `Form`: oxblood ground instead of the system gray.
    func themedList() -> some View {
        scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
    }
}

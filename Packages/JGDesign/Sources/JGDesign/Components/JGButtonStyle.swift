import SwiftUI

/// Buttons of the design system (docs/DESIGN.md §6–7): normal-case 13 pt medium (primary semibold), radius medium.
public struct JGButtonStyle: ButtonStyle {
    /// Visual weight.
    public enum Kind: Sendable {
        /// Filled `text.primary` block; one per screen.
        case primary
        /// Outlined.
        case secondary
        /// Text only, for low-emphasis actions.
        case tertiary
        /// Outlined, danger text.
        case destructive
    }

    private let kind: Kind

    public init(_ kind: Kind) {
        self.kind = kind
    }

    public func makeBody(configuration: Configuration) -> some View {
        JGButtonBody(kind: kind, configuration: configuration)
    }
}

/// A button's look in its states (0.7.0, Windows WIN-111): under the pointer a secondary button fills with `bg.raised`
/// and its outline lightens to `text.tertiary`; a primary one dims to 88 % and lifts 1 pt. Pressed: 75 %.
private struct JGButtonBody: View {
    let kind: JGButtonStyle.Kind
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.jgReducesMotion) private var appReducesMotion
    @State private var isHovered = false

    var body: some View {
        let hover = isHovered && isEnabled
        configuration.label
            .jgTextStyle(.button)
            .fontWeight(kind == .primary ? .semibold : nil)
            .lineLimit(1)
            .foregroundStyle(isEnabled ? foreground : JGColor.textTertiary)
            .padding(.horizontal, kind == .tertiary ? JGSpacing.xs : JGSpacing.m)
            .frame(minHeight: JGMetrics.controlHeight)
            .background(background(hover: hover), in: JGShape(.medium))
            .overlay {
                if kind == .secondary || kind == .destructive {
                    JGShape(.medium).strokeBorder(hover ? JGColor.textTertiary : JGColor.lineStrong, lineWidth: JGMetrics.outlineWidth)
                }
            }
            .opacity(configuration.isPressed ? JGMetrics.pressedOpacity : kind == .primary && hover ? JGMetrics.primaryHoverOpacity : 1)
            .offset(y: kind == .primary && hover && !configuration.isPressed ? -JGMetrics.outlineWidth : 0)
            .contentShape(JGShape(.medium))
            .onHover { isHovered = $0 }
            .animation(
                systemReduceMotion || appReducesMotion || JGMotion.isReducedByApp ? nil : JGMotion.curve(JGMotion.hoverDuration),
                value: hover
            )
    }

    private func background(hover: Bool) -> JGColorToken {
        switch kind {
        case .primary: JGColor.textPrimary
        case .secondary, .destructive: hover ? JGColor.bgRaised : JGColor.bgPanel
        case .tertiary: JGColor.bgPanel
        }
    }

    private var foreground: JGColorToken {
        switch kind {
        case .primary: JGColor.bgBase
        case .secondary, .tertiary: JGColor.textPrimary
        case .destructive: JGColor.danger
        }
    }
}

public extension ButtonStyle where Self == JGButtonStyle {
    /// `.buttonStyle(.jg(.primary))`
    static func jg(_ kind: JGButtonStyle.Kind) -> JGButtonStyle {
        JGButtonStyle(kind)
    }
}

#Preview {
    HStack(spacing: JGSpacing.xs) {
        Button(String("Add Folder")) {}.buttonStyle(.jg(.primary))
        Button(String("Reveal in Finder")) {}.buttonStyle(.jg(.secondary))
        Button(String("Cancel")) {}.buttonStyle(.jg(.tertiary))
        Button(String("Move to Trash")) {}.buttonStyle(.jg(.destructive))
        Button(String("Disabled")) {}.buttonStyle(.jg(.primary)).disabled(true)
    }
    .padding(JGSpacing.l)
    .background(JGColor.bgBase)
}

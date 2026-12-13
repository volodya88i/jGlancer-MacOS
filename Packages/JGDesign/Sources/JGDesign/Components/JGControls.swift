import SwiftUI

/// A segmented control (0.7.0, Windows WIN-111): a track with a `line.strong` hairline and 2 pt inside; the chosen
/// choice sits on a `text.primary` fill in `bg.base` text, which glides to a new choice on the motion curve (at once
/// under Reduce Motion). The others are `text.secondary`.
public struct JGSegmented<Value: Hashable>: View {
    @Binding private var selection: Value
    private let options: [(Value, Text)]
    @Namespace private var chosen
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.jgReducesMotion) private var appReducesMotion

    public init(selection: Binding<Value>, options: [(Value, Text)]) {
        _selection = selection
        self.options = options
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let isOn = value == selection
                Button {
                    withAnimation(glide) { selection = value }
                } label: {
                    title
                        .jgTextStyle(.button)
                        .lineLimit(1)
                        .foregroundStyle(isOn ? JGColor.bgBase : JGColor.textSecondary)
                        .padding(.horizontal, JGSpacing.s)
                        .frame(height: JGMetrics.controlHeightCompact - 2 * Self.inset)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: JGMetrics.segmentRadius, style: .continuous)
                                    .fill(JGColor.textPrimary)
                                    .matchedGeometryEffect(id: "chosen", in: chosen)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(Self.inset)
        .overlay(JGShape(.medium).strokeBorder(JGColor.lineStrong, lineWidth: JGMetrics.outlineWidth))
        .fixedSize()
    }

    /// The chosen fill's move to a new choice; none under Reduce Motion.
    private var glide: Animation? {
        systemReduceMotion || appReducesMotion || JGMotion.isReducedByApp ? nil : JGMotion.curve(JGMotion.glideDuration)
    }

    /// The outline and the gap inside it.
    private static var inset: CGFloat {
        JGMetrics.outlineWidth + JGSpacing.xxs / 2
    }
}

/// A switch in the app's accent, its label on the left.
public struct JGSwitchToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: JGSpacing.s) {
            configuration.label
            let knob = JGMetrics.switchHeight - 2 * JGMetrics.switchKnobInset
            Capsule()
                .fill(configuration.isOn ? AnyShapeStyle(JGColor.accent) : AnyShapeStyle(JGColor.bgRaised))
                .frame(width: JGMetrics.switchWidth, height: JGMetrics.switchHeight)
                .overlay {
                    if !configuration.isOn {
                        Capsule().strokeBorder(JGColor.lineStrong, lineWidth: JGMetrics.outlineWidth)
                    }
                }
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? AnyShapeStyle(JGColor.accentOn) : AnyShapeStyle(JGColor.textSecondary))
                        .frame(width: knob, height: knob)
                        .padding(JGMetrics.switchKnobInset)
                }
        }
        .contentShape(Rectangle())
        .onTapGesture { configuration.isOn.toggle() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

/// A check box in the app's accent, its label on the right.
public struct JGCheckboxToggleStyle: ToggleStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: JGSpacing.xs) {
            JGShape(.small)
                .fill(configuration.isOn ? AnyShapeStyle(JGColor.accent) : AnyShapeStyle(.clear))
                .overlay {
                    if configuration.isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: JGTextStyle.mono.size, weight: .bold))
                            .foregroundStyle(JGColor.accentOn)
                    } else {
                        JGShape(.small).strokeBorder(JGColor.lineStrong, lineWidth: JGMetrics.outlineWidth)
                    }
                }
                .frame(width: JGMetrics.checkboxSide, height: JGMetrics.checkboxSide)
            configuration.label
        }
        .contentShape(Rectangle())
        .onTapGesture { configuration.isOn.toggle() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

public extension ToggleStyle where Self == JGSwitchToggleStyle {
    /// `.toggleStyle(.jgSwitch)`
    static var jgSwitch: JGSwitchToggleStyle {
        JGSwitchToggleStyle()
    }
}

public extension ToggleStyle where Self == JGCheckboxToggleStyle {
    /// `.toggleStyle(.jgCheckbox)`
    static var jgCheckbox: JGCheckboxToggleStyle {
        JGCheckboxToggleStyle()
    }
}

import SwiftUI

/// A title drawn three times, as the app's logo is (0.7.0, Windows WIN-112): an `accent` copy shifted left and a
/// `live` copy shifted right under the `text.primary` text. Flat: no blur, glow or gradient. Increase Contrast shows the
/// text alone; screen readers read it once.
public struct JGChromaticText: View {
    private let text: String
    private let style: JGTextStyle
    @Environment(\.colorSchemeContrast) private var contrast

    public init(_ text: String, style: JGTextStyle = .display) {
        self.text = text
        self.style = style
    }

    public var body: some View {
        ZStack {
            if contrast != .increased {
                copy.foregroundStyle(JGColor.accent).offset(x: -JGMetrics.chromaticOffset)
                copy.foregroundStyle(JGColor.live).offset(x: JGMetrics.chromaticOffset)
            }
            copy.foregroundStyle(JGColor.textPrimary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityAddTraits(.isHeader)
    }

    private var copy: some View {
        Text(verbatim: text).jgTextStyle(style)
    }
}

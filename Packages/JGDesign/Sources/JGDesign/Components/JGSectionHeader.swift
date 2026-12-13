import SwiftUI

/// A small uppercase section label such as `LIBRARY` (docs/DESIGN.md §6).
///
/// VoiceOver reads it as a header.
public struct JGSectionHeader: View {
    private let title: Text
    private let number: Int?

    /// Creates a header. Pass a localized `Text`; it is uppercased at display time. With a `number` it reads as a
    /// numbered kicker, "01 — LOOK" (0.7.0, Windows WIN-111).
    public init(_ title: Text, number: Int? = nil) {
        self.title = title
        self.number = number
    }

    public var body: some View {
        (number.map { Text(verbatim: String(format: "%02d — ", $0)) + title } ?? title)
            .jgTextStyle(.label)
            .foregroundStyle(JGColor.textTertiary)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: JGSpacing.m) {
        JGSectionHeader(Text(verbatim: "Folders"))
        JGSectionHeader(Text(verbatim: "Albums"))
    }
    .padding(JGSpacing.l)
    .background(JGColor.bgBase)
}

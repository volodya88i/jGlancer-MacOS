import Foundation

/// ICU regular expressions for the lookup's text clean-up (they need lookbehind and Unicode word boundaries).
enum TextPattern {
    static func replace(_ pattern: String, in text: String, with template: String = "", ignoringCase: Bool = true) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: ignoringCase ? [.caseInsensitive] : []) else {
            return text
        }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// `text` split at the first match of `pattern` into the part before and after; nil without a match.
    static func splitOnce(_ pattern: String, _ text: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text)
        else { return nil }
        return (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
    }
}

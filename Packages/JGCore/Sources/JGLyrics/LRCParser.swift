import Foundation

/// Reads LRC text (Windows W-137): `[mm:ss.xx]` line starts (several on one line repeat it), `[offset:±ms]`, enhanced
/// `<mm:ss.xx>` word starts, other `[tag:value]` lines ignored. Text without any line start is unsynced text, line by
/// line. Tolerant: what it does not understand is left out, never an error.
public enum LRCParser {
    /// The text of `lrc`, or nil when it holds no words.
    public static func parse(_ lrc: String?) -> SongLyrics? {
        guard let lrc, !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let rows = lrc.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var offset = 0.0
        var timed: [TimedRow] = []
        var untimed: [String] = []
        for raw in rows {
            let row = raw.trimmingCharacters(in: .whitespaces)
            var starts: [Double] = []
            var rest = Substring(row)
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = String(rest[rest.index(after: rest.startIndex) ..< close])
                if let start = time(tag) {
                    starts.append(start)
                } else if let (key, value) = metaTag(tag) {
                    if key.lowercased() == "offset", let milliseconds = Double(value.trimmingCharacters(in: .whitespaces)) {
                        // A positive offset shows the text sooner.
                        offset = milliseconds / 1000
                    }
                } else {
                    // Not a tag: the line's text starts with a bracket.
                    break
                }
                rest = rest[rest.index(after: close)...].drop { $0 == " " || $0 == "\t" }
            }
            let body = String(rest)
            if !starts.isEmpty {
                for start in starts {
                    timed.append(TimedRow(start: start, order: timed.count, body: body))
                }
            } else if row.isEmpty || !body.isEmpty {
                // A metadata-only row leaves nothing; an empty row is a paragraph break in unsynced text.
                untimed.append(body)
            }
        }
        return timed.isEmpty ? plain(untimed) : synced(timed, offset: offset)
    }

    /// A timed row: its start, its place in the file (ties keep it), its text.
    private struct TimedRow {
        let start: Double
        let order: Int
        let body: String
    }

    private static func synced(_ timed: [TimedRow], offset: Double) -> SongLyrics? {
        var lines: [LyricLine] = []
        for entry in timed.sorted(by: { ($0.start, $0.order) < ($1.start, $1.order) }) {
            let line = line(start: max(0, entry.start - offset), body: entry.body, offset: offset)
            // One break between verses is enough.
            if line.isBreak, lines.last?.isBreak ?? true {
                continue
            }
            lines.append(line)
        }
        return lines.contains { !$0.isBreak } ? SongLyrics(lines: lines, isSynced: true) : nil
    }

    private static func plain(_ untimed: [String]) -> SongLyrics? {
        let trimmed = untimed.map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = trimmed.firstIndex(where: { !$0.isEmpty }), let last = trimmed.lastIndex(where: { !$0.isEmpty })
        else { return nil }
        var lines: [LyricLine] = []
        for text in trimmed[first ... last] {
            if text.isEmpty, lines.last?.isBreak == true {
                continue
            }
            lines.append(LyricLine(start: 0, text: collapse(removingWordTags(text))))
        }
        return SongLyrics(lines: lines, isSynced: false)
    }

    /// A line's text and, with enhanced tags, its words.
    private static func line(start: Double, body: String, offset: Double) -> LyricLine {
        let marks = wordTags(in: body)
        guard let firstMark = marks.first else {
            return LyricLine(start: start, text: collapse(body))
        }
        var words: [LyricWord] = []
        var end: Double?
        // The line's text is the pieces between the tags as they stand (their spaces included).
        var pieces: [String] = []
        let lead = String(body[..<firstMark.range.lowerBound])
        if !lead.trimmingCharacters(in: .whitespaces).isEmpty {
            words.append(LyricWord(start: start, text: collapse(lead)))
            pieces.append(lead)
        }
        for (index, mark) in marks.enumerated() {
            let to = index + 1 < marks.count ? marks[index + 1].range.lowerBound : body.endIndex
            let text = String(body[mark.range.upperBound ..< to])
            let wordStart = time(mark.time).map { max(0, $0 - offset) } ?? start
            pieces.append(text)
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                // A last tag with nothing after it: where the last word ends.
                if index == marks.count - 1 {
                    end = wordStart
                }
                continue
            }
            words.append(LyricWord(start: wordStart, text: collapse(text)))
        }
        guard !words.isEmpty else { return LyricLine(start: start, text: "") }
        return LyricLine(start: start, text: collapse(pieces.joined()), words: words, wordsEnd: end)
    }

    /// Seconds of `mm:ss`, `mm:ss.x`, `mm:ss.xx`, `mm:ss.xxx` or `mm:ss:xx`.
    static func time(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, (1 ... 3).contains(parts[0].count), parts[0].allSatisfy(\.isASCIIDigit),
              let minutes = Int(parts[0])
        else { return nil }
        let rest = parts[1]
        guard let separator = rest.firstIndex(where: { $0 == "." || $0 == ":" }) else {
            guard (1 ... 2).contains(rest.count), rest.allSatisfy(\.isASCIIDigit), let seconds = Int(rest), seconds < 60
            else { return nil }
            return Double(minutes * 60 + seconds)
        }
        let whole = rest[..<separator]
        let fraction = rest[rest.index(after: separator)...]
        guard (1 ... 2).contains(whole.count), whole.allSatisfy(\.isASCIIDigit), let seconds = Int(whole), seconds < 60,
              (1 ... 3).contains(fraction.count), fraction.allSatisfy(\.isASCIIDigit), let part = Double("0." + fraction)
        else { return nil }
        return Double(minutes * 60 + seconds) + part
    }

    /// `key:value` of a metadata tag (`ar:`, `ti:`, `offset:`, `#:` …).
    private static func metaTag(_ tag: String) -> (String, String)? {
        guard let colon = tag.firstIndex(of: ":") else { return nil }
        let key = tag[..<colon]
        guard !key.isEmpty, key.allSatisfy({ ($0.isASCII && $0.isLetter) || $0 == "#" }) else { return nil }
        return (String(key), String(tag[tag.index(after: colon)...]))
    }

    private static func wordTags(in body: String) -> [(range: Range<String.Index>, time: String)] {
        var found: [(Range<String.Index>, String)] = []
        var cursor = body.startIndex
        while let open = body[cursor...].firstIndex(of: "<"), let close = body[open...].firstIndex(of: ">") {
            let inner = String(body[body.index(after: open) ..< close])
            if time(inner) != nil {
                found.append((open ..< body.index(after: close), inner))
            }
            cursor = body.index(after: open)
        }
        return found
    }

    private static func removingWordTags(_ text: String) -> String {
        var result = text
        for mark in wordTags(in: text).reversed() {
            result.removeSubrange(mark.range)
        }
        return result
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private extension Character {
    var isASCIIDigit: Bool {
        isASCII && isNumber
    }
}

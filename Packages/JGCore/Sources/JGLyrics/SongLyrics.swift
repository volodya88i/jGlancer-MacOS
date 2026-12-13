import Foundation

/// A word of a line with its own start (an enhanced LRC `<mm:ss.xx>` tag), in seconds.
public struct LyricWord: Equatable, Sendable {
    public let start: Double
    public let text: String

    public init(start: Double, text: String) {
        self.start = start
        self.text = text
    }
}

/// A line of a song's text: where it starts (seconds; 0 for text without timing), its text (empty for a break between
/// verses), and its words when they are timed one by one, with `wordsEnd` where the last word ends when the file says.
public struct LyricLine: Equatable, Sendable {
    public let start: Double
    public let text: String
    public let words: [LyricWord]?
    public let wordsEnd: Double?

    public init(start: Double, text: String, words: [LyricWord]? = nil, wordsEnd: Double? = nil) {
        self.start = start
        self.text = text
        self.words = words
        self.wordsEnd = wordsEnd
    }

    /// A break between verses: nothing is sung until the next line.
    public var isBreak: Bool {
        text.isEmpty
    }
}

/// A song's text (MAC-073, Windows W-137): lines in the order they are sung. Synced text has a start for every line
/// (sorted by it); unsynced text is lines only. An instrumental has no lines.
public struct SongLyrics: Equatable, Sendable {
    public let lines: [LyricLine]
    public let isSynced: Bool
    public let isInstrumental: Bool

    public init(lines: [LyricLine], isSynced: Bool, isInstrumental: Bool = false) {
        self.lines = lines
        self.isSynced = isSynced
        self.isInstrumental = isInstrumental
    }

    /// A song without words (lrclib.net says so).
    public static let instrumental = SongLyrics(lines: [], isSynced: false, isInstrumental: true)

    /// Whether any line has its words timed one by one.
    public var hasWordTiming: Bool {
        lines.contains { ($0.words?.count ?? 0) > 1 }
    }

    /// The text as plain lines (for copying).
    public var text: String {
        lines.map(\.text).joined(separator: "\n")
    }
}

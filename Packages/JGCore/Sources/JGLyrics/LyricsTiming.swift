import Foundation

/// Where a song's synced text is at a moment (Windows W-137): the line sung, and how far into its words.
public enum LyricsTiming {
    /// A wait before the first line, or a break, shorter than this shows no dots (seconds).
    public static let shortestPause = 3.0
    /// The longest a last timed word is held when nothing says where it ends (seconds).
    public static let lastWordHold = 1.2

    /// The index of the line sung at `time`: the last one started; -1 before the first.
    public static func lineAt(_ lines: [LyricLine], time: Double) -> Int {
        var low = 0
        var high = lines.count - 1
        var found = -1
        while low <= high {
            let middle = (low + high) / 2
            if lines[middle].start <= time {
                found = middle
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return found
    }

    /// Where line `index` ends: the next line's start, else the song's end (or an hour on).
    public static func lineEnd(_ lines: [LyricLine], index: Int, duration: Double?) -> Double {
        if index + 1 < lines.count {
            return lines[index + 1].start
        }
        if let duration, duration > 0 {
            return max(duration, lines[index].start)
        }
        return lines[index].start + 3600
    }

    /// A pause shown as dots: before the first line, or in a break, when it lasts at least `shortestPause`.
    public struct Pause: Equatable, Sendable {
        /// The break's line, or -1 before the first line.
        public let line: Int
        public let start: Double
        public let end: Double
        /// How far it has gone, 0 … 1.
        public let progress: Double
    }

    /// The pause at `time`, or nil while words are sung.
    public static func pauseAt(_ lines: [LyricLine], time: Double, duration: Double?) -> Pause? {
        guard let first = lines.first else { return nil }
        let index = lineAt(lines, time: time)
        let start: Double
        let end: Double
        if index < 0 {
            (start, end) = (0, first.start)
        } else if lines[index].isBreak {
            (start, end) = (lines[index].start, lineEnd(lines, index: index, duration: duration))
        } else {
            return nil
        }
        guard end - start >= shortestPause else { return nil }
        return Pause(line: index, start: start, end: end, progress: min(max((time - start) / (end - start), 0), 1))
    }

    /// How much of a line's timed words is sung at `time`: whole words sung, and the fraction of the word being sung
    /// (0 … 1). A line without timed words gives (0, 0) before it and (all, 0) once started.
    public static func wordsAt(_ line: LyricLine, time: Double, lineEnd: Double) -> (sung: Int, partial: Double) {
        guard let words = line.words, !words.isEmpty else {
            return time >= line.start ? (Int.max, 0) : (0, 0)
        }
        for index in words.indices {
            if time < words[index].start {
                return (index, 0)
            }
            let end = index + 1 < words.count
                ? words[index + 1].start
                : min(line.wordsEnd ?? words[index].start + lastWordHold, lineEnd)
            if time < end {
                return (index, end > words[index].start ? (time - words[index].start) / (end - words[index].start) : 1)
            }
        }
        return (words.count, 0)
    }
}

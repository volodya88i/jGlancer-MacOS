import Foundation
import Testing
@testable import JGLyrics

struct LRCParserTests {
    @Test func readsStampsOffsetsAndRepeats() throws {
        let lyrics = try #require(LRCParser.parse("""
        [ar:Someone]
        [offset:+500]
        [00:12.50]First line
        [00:20.00][01:10.0]Chorus
        [00:15.123]  Second   line
        """))
        #expect(lyrics.isSynced)
        #expect(lyrics.lines.map(\.text) == ["First line", "Second line", "Chorus", "Chorus"])
        #expect(lyrics.lines.map(\.start) == [12.0, 14.623, 19.5, 69.5])
    }

    @Test func dropsLeadingAndRepeatedBreaks() throws {
        let lyrics = try #require(LRCParser.parse("[00:01.00]\n[00:02.00]One\n[00:05.00]\n[00:06.00]\n[00:09.00]Two"))
        #expect(lyrics.lines.map(\.text) == ["One", "", "Two"])
    }

    @Test func readsTimedWords() throws {
        let lyrics = try #require(LRCParser.parse("[00:10.00]<00:10.00>Hel<00:10.50>lo <00:11.00>world<00:12.00>"))
        let line = try #require(lyrics.lines.first)
        #expect(line.text == "Hello world")
        #expect(line.words?.map(\.text) == ["Hel", "lo", "world"])
        #expect(line.words?.map(\.start) == [10, 10.5, 11])
        #expect(line.wordsEnd == 12)
        #expect(lyrics.hasWordTiming)
    }

    @Test func plainTextKeepsParagraphs() throws {
        let lyrics = try #require(LRCParser.parse("\n\nVerse one\nstill one\n\n\n\nVerse two\n\n"))
        #expect(!lyrics.isSynced)
        #expect(lyrics.lines.map(\.text) == ["Verse one", "still one", "", "Verse two"])
    }

    @Test func nothingToShow() {
        #expect(LRCParser.parse(nil) == nil)
        #expect(LRCParser.parse("  \n ") == nil)
        #expect(LRCParser.parse("[ti:Title]\n[ar:Artist]") == nil)
        #expect(LRCParser.parse("[00:01.00]\n[00:02.00]") == nil)
    }

    @Test func timeStamps() {
        #expect(LRCParser.time("01:02") == 62)
        #expect(LRCParser.time("1:02.5") == 62.5)
        #expect(LRCParser.time("100:00:25") == 6000.25)
        #expect(LRCParser.time("00:60.00") == nil)
        #expect(LRCParser.time("ar:x") == nil)
    }
}

struct LyricsTimingTests {
    private let lines = [
        LyricLine(start: 5, text: "One"),
        LyricLine(start: 8, text: ""),
        LyricLine(start: 12, text: "Two", words: [LyricWord(start: 12, text: "Tw"), LyricWord(start: 13, text: "o")]),
    ]

    @Test func lineSung() {
        #expect(LyricsTiming.lineAt(lines, time: 0) == -1)
        #expect(LyricsTiming.lineAt(lines, time: 5) == 0)
        #expect(LyricsTiming.lineAt(lines, time: 11.9) == 1)
        #expect(LyricsTiming.lineAt(lines, time: 100) == 2)
    }

    @Test func pausesOfThreeSecondsOrMore() throws {
        let before = try #require(LyricsTiming.pauseAt(lines, time: 2.5, duration: 30))
        #expect(before.line == -1)
        #expect(before.progress == 0.5)
        let inBreak = try #require(LyricsTiming.pauseAt(lines, time: 10, duration: 30))
        #expect(inBreak.line == 1)
        #expect(LyricsTiming.pauseAt(lines, time: 6, duration: 30) == nil)
        #expect(LyricsTiming.pauseAt([LyricLine(start: 2, text: "Soon")], time: 1, duration: nil) == nil)
    }

    @Test func wordsSung() {
        let line = lines[2]
        #expect(LyricsTiming.wordsAt(line, time: 11, lineEnd: 20) == (0, 0))
        #expect(LyricsTiming.wordsAt(line, time: 12.5, lineEnd: 20) == (0, 0.5))
        #expect(LyricsTiming.wordsAt(line, time: 13.6, lineEnd: 20) == (1, 0.5))
        #expect(LyricsTiming.wordsAt(line, time: 15, lineEnd: 20) == (2, 0))
        #expect(LyricsTiming.wordsAt(lines[0], time: 6, lineEnd: 8).sung == Int.max)
    }
}

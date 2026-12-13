import Foundation
import Testing
@testable import JGLyrics

struct LyricsQueryTests {
    private func url(_ name: String) -> URL {
        URL(fileURLWithPath: "/Music/" + name)
    }

    @Test func tagsComeFirst() throws {
        let query = try #require(LyricsQuery.make(title: " Song  ", artist: "Artist", album: nil, duration: 201.4, url: url("x.mp3")))
        #expect(query == LyricsQuery(title: "Song", artist: "Artist", duration: 201.4))
        #expect(query.key == "2|song|artist||201|tags")
    }

    @Test func fileNamesLoseSitesAndTrackNumbers() throws {
        let site = try #require(LyricsQuery.make(
            title: nil,
            artist: nil,
            album: nil,
            duration: nil,
            url: url("spotifydown.com - promise.mp3")
        ))
        #expect(site.title == "promise")
        #expect(site.artist == nil)
        let numbered = try #require(LyricsQuery.make(
            title: nil,
            artist: nil,
            album: nil,
            duration: nil,
            url: url("07. Band – Song_Name.flac")
        ))
        #expect(numbered == LyricsQuery(title: "Song Name", artist: "Band", fromFileName: true))
        let bracket = try #require(LyricsQuery.make(title: nil, artist: nil, album: nil, duration: nil, url: url("Song [www.site.ru].mp3")))
        #expect(bracket.title == "Song")
    }

    @Test func searchesDropDecorations() {
        #expect(LyricsQuery(title: "Song (Official Video) [HD]").bareTitle == "Song")
        #expect(LyricsQuery(title: "Song (feat. Other)").bareTitle == "Song")
        #expect(LyricsQuery(title: "Песня (премьера клипа)").bareTitle == "Песня")
        #expect(LyricsQuery(title: "(Official Video)").bareTitle == "(Official Video)")
    }

    @Test func firstOfSeveralArtists() {
        #expect(LyricsQuery(title: "T", artist: "shortomi, STOPBAN").withFirstArtist?.artist == "shortomi")
        #expect(LyricsQuery(title: "T", artist: "A feat. B").withFirstArtist?.artist == "A")
        #expect(LyricsQuery(title: "T", artist: "AC/DC").withFirstArtist == nil)
    }

    @Test func normalizing() {
        #expect(LyricsQuery.normalize("Ёлка, Café!") == "елка cafe")
        #expect(LyricsQuery.normalize(nil).isEmpty)
    }
}

struct LRCLibTests {
    private func record(_ id: Int64, _ title: String, _ artist: String, _ duration: Double?, synced: Bool = false) -> LRCLibRecord {
        LRCLibRecord(
            id: id, trackName: title, artistName: artist, albumName: nil, duration: duration, instrumental: false,
            plainLyrics: "words", syncedLyrics: synced ? "[00:01.00]words" : nil
        )
    }

    @Test func addresses() {
        let query = LyricsQuery(title: "Song & Co", artist: "Band", album: "LP", duration: 200.6)
        #expect(LRCLib.getURL(query)?.absoluteString
            == "https://lrclib.net/api/get?artist_name=Band&track_name=Song%20%26%20Co&album_name=LP&duration=201")
        #expect(LRCLib.searchURL(query)?.absoluteString == "https://lrclib.net/api/search?track_name=Song%20%26%20Co&artist_name=Band")
        #expect(LRCLib.looseSearchURL(query)?.absoluteString == "https://lrclib.net/api/search?q=Band%20Song%20%26%20Co")
        let fromName = LyricsQuery(title: "B", artist: "A", fromFileName: true)
        #expect(LRCLib.getURL(fromName) == nil)
        #expect(LRCLib.searchURL(fromName)?.absoluteString == "https://lrclib.net/api/search?q=A%20B")
    }

    @Test func choosesThisSongSyncedFirst() {
        let query = LyricsQuery(title: "Song", artist: "Band", duration: 200)
        let records = [
            record(1, "Song", "Band", 260), record(2, "Other", "Band", 200), record(3, "Song (Live)", "Band", 202),
            record(4, "Song", "Band feat. X", 199, synced: true),
        ]
        #expect(LRCLib.best(records, for: query)?.id == 4)
        #expect(LRCLib.best([record(1, "Song", "Band", 260)], for: query) == nil)
        // Without length or artist a title alone is any song of that name.
        #expect(LRCLib.best([record(1, "Song", "Band", 200)], for: LyricsQuery(title: "Song")) == nil)
    }

    @Test func fileNameHalvesEitherWay() {
        let query = LyricsQuery(title: "Band", artist: "Song", fromFileName: true)
        #expect(LRCLib.best([record(7, "Song", "Band", nil)], for: query)?.id == 7)
    }

    @Test func parsesAnswers() {
        let one = Data(#"{"id":5,"trackName":"T","artistName":"A","duration":180.0,"instrumental":true}"#.utf8)
        #expect(LRCLib.parseRecord(one)?.lyrics?.isInstrumental == true)
        let list = Data(#"[{"id":1,"name":"T","syncedLyrics":"[00:01.00]x"},{"nope":1},3]"#.utf8)
        #expect(LRCLib.parseSearch(list).map(\.id) == [1])
        #expect(LRCLib.parseSearch(Data("oops".utf8)).isEmpty)
    }
}

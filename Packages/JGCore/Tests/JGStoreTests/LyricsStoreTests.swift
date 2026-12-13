import Foundation
import Testing
@testable import JGStore

/// lrclib.net's answers kept per version of a song file (MAC-073).
struct LyricsStoreTests {
    @Test func keepsAnswersPerVersionOfTheFile() async throws {
        let store = try LibraryStore.inMemory()
        let asked = Date(timeIntervalSince1970: 1_800_000_000)
        let found = StoredLyrics(found: true, instrumental: false, synced: "[00:01.00]Hi", plain: "Hi", askedAt: asked, query: "q")
        try await store.saveLyrics(found, path: "/m/song.mp3", size: 10, modified: 20)
        #expect(try await store.lyrics(path: "/m/song.mp3", size: 10, modified: 20) == found)
        // Another version of the file has no answer yet.
        #expect(try await store.lyrics(path: "/m/song.mp3", size: 11, modified: 20) == nil)
        let miss = StoredLyrics(found: false, instrumental: false, synced: nil, plain: nil, askedAt: asked, query: "q2")
        try await store.saveLyrics(miss, path: "/m/song.mp3", size: 11, modified: 20)
        #expect(try await store.lyrics(path: "/m/song.mp3", size: 11, modified: 20) == miss)
        #expect(try await store.lyrics(path: "/m/song.mp3", size: 10, modified: 20) == nil)
    }
}

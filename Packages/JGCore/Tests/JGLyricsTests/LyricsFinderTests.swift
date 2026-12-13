import Foundation
import Testing
@testable import JGLyrics

/// A memory in a dictionary.
private actor TestMemory: LyricsMemory {
    var records: [String: LyricsRecord] = [:]

    func recall(path: String, size _: Int64, modified _: Int64) -> LyricsRecord? {
        records[path]
    }

    func remember(_ record: LyricsRecord, path: String, size _: Int64, modified _: Int64) {
        records[path] = record
    }
}

/// Counts and answers requests.
private final class Server: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [String] = []
    let answer: @Sendable (URL) -> (String, Int)

    init(_ answer: @escaping @Sendable (URL) -> (String, Int)) {
        self.answer = answer
    }

    var requests: [String] {
        lock.withLock { asked }
    }

    var fetch: LyricsFetch {
        { [self] request in
            let url = try #require(request.url)
            lock.withLock { asked.append(url.absoluteString) }
            let (body, status) = answer(url)
            return (Data(body.utf8), status)
        }
    }
}

struct LyricsFinderTests {
    private func song(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("not really a song".utf8).write(to: url)
        return url
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lyrics-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func lrcFileBesideTheSongWins() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try song("Band - Song.mp3", in: dir)
        try "[00:01.00]From the file".write(to: dir.appendingPathComponent("Band - Song.lrc"), atomically: true, encoding: .utf8)
        let server = Server { _ in ("[]", 200) }
        let finder = LyricsFinder(memory: nil, userAgent: "test", fetch: server.fetch)
        let result = await finder.find(url, song: SongInfo(), online: true)
        #expect(result.source == .file)
        #expect(result.lyrics?.lines.first?.text == "From the file")
        #expect(server.requests.isEmpty)
    }

    @Test func asksOnlyWithConsent() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try song("x.mp3", in: dir)
        let server = Server { _ in ("[]", 200) }
        let finder = LyricsFinder(memory: nil, userAgent: "test", fetch: server.fetch)
        let info = SongInfo(title: "Song", artist: "Band", duration: 200)
        #expect(await finder.find(url, song: info, online: nil).state == .needsConsent)
        #expect(await finder.find(url, song: info, online: false).state == .notFound)
        #expect(server.requests.isEmpty)
    }

    @Test func remembersLRCLibsAnswerAndMisses() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try song("x.mp3", in: dir)
        let memory = TestMemory()
        let server = Server { url in
            url.path.hasSuffix("/get")
                ? (#"{"id":1,"trackName":"Song","artistName":"Band","syncedLyrics":"[00:02.00]Hi"}"#, 200)
                : ("[]", 200)
        }
        let info = SongInfo(title: "Song", artist: "Band", duration: 200)
        let first = await LyricsFinder(memory: memory, userAgent: "test", fetch: server.fetch).find(url, song: info, online: true)
        #expect(first.source == .lrcLib)
        #expect(first.lyrics?.isSynced == true)
        // A new run: the library's memory answers, nothing is asked.
        let again = await LyricsFinder(memory: memory, userAgent: "test", fetch: server.fetch).find(url, song: info, online: true)
        #expect(again == first)
        #expect(server.requests.count == 1)
    }

    @Test func aMissTriesEverySearchOnceThenWaits() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try song("x.mp3", in: dir)
        let memory = TestMemory()
        let server = Server { url in url.path.hasSuffix("/get") ? ("", 404) : ("[]", 200) }
        let info = SongInfo(title: "Song", artist: "A & B", duration: 200)
        let finder = LyricsFinder(memory: memory, userAgent: "test", fetch: server.fetch)
        #expect(await finder.find(url, song: info, online: true).state == .notFound)
        // Exact, search, first artist, free text.
        #expect(server.requests.count == 4)
        #expect(await finder.find(url, song: info, online: true).state == .notFound)
        #expect(server.requests.count == 4)
        // Another query asks again.
        _ = await finder.find(url, song: SongInfo(title: "Other", artist: "C", duration: 200), online: true)
        #expect(server.requests.count > 4)
    }

    @Test func unreachableIsNotRemembered() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try song("x.mp3", in: dir)
        let memory = TestMemory()
        let server = Server { _ in ("", 503) }
        let finder = LyricsFinder(memory: memory, userAgent: "test", fetch: server.fetch)
        #expect(await finder.find(url, song: SongInfo(title: "Song", artist: "Band"), online: true).state == .unreachable)
        #expect(await memory.records.isEmpty)
    }
}

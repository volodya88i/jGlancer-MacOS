import Foundation

/// Where a song's text came from (the credit under it).
public enum LyricsSource: Sendable {
    case file
    case tags
    case lrcLib
}

/// What a search ended with.
public enum LyricsState: Sendable {
    /// A text (or an instrumental) to show.
    case found
    /// Nowhere: no file, no tags, nothing at lrclib.net (or looking there is off).
    case notFound
    /// Nothing here, and the user has not said yet whether lrclib.net may be asked.
    case needsConsent
    /// lrclib.net could not be reached (offline, busy): nothing is remembered, the next try asks again.
    case unreachable
}

/// A search's answer.
public struct LyricsResult: Equatable, Sendable {
    public let state: LyricsState
    public let lyrics: SongLyrics?
    public let source: LyricsSource?

    public init(_ state: LyricsState, lyrics: SongLyrics? = nil, source: LyricsSource? = nil) {
        self.state = state
        self.lyrics = lyrics
        self.source = source
    }
}

/// What the player knows of a song: its tags (nil until read) and its length.
public struct SongInfo: Equatable, Sendable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var duration: Double?

    public init(title: String? = nil, artist: String? = nil, album: String? = nil, duration: Double? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }
}

/// lrclib.net's answer for one version of a file, as the library keeps it.
public struct LyricsRecord: Equatable, Sendable {
    public var found: Bool
    public var instrumental: Bool
    public var synced: String?
    public var plain: String?
    public var askedAt: Date
    /// `LyricsQuery.key` of the query asked; a miss holds only for the same query.
    public var query: String?

    public init(found: Bool, instrumental: Bool, synced: String?, plain: String?, askedAt: Date, query: String?) {
        self.found = found
        self.instrumental = instrumental
        self.synced = synced
        self.plain = plain
        self.askedAt = askedAt
        self.query = query
    }
}

/// Where lrclib.net's answers are kept between runs (the library's `lyrics` table).
public protocol LyricsMemory: Sendable {
    func recall(path: String, size: Int64, modified: Int64) async -> LyricsRecord?
    func remember(_ record: LyricsRecord, path: String, size: Int64, modified: Int64) async
}

/// Asks a web address: the answer's body and HTTP status.
public typealias LyricsFetch = @Sendable (URLRequest) async throws -> (Data, Int)

/// Finds a song's text (MAC-073, Windows W-137), first where it lies on this Mac, then online: a `.lrc` file beside
/// the song (same name), the text in its tags, the library's memory of what lrclib.net answered for this version of the
/// file, and lrclib.net itself when Settings → Playback → Song Text allows it (D-133). Synced text wins over plain
/// text wherever that came from. A miss at lrclib.net is asked again after `retryMissAfter`, or for another query.
public actor LyricsFinder {
    /// lrclib.net may learn a song later: a miss is asked again after this.
    public static let retryMissAfter: TimeInterval = 7 * 24 * 3600

    private let memory: (any LyricsMemory)?
    private let userAgent: String
    private let fetch: LyricsFetch
    /// Texts found this run, by path (with the file's version): going back to a song shows its text at once. Misses
    /// are not kept: a `.lrc` put beside the song shows the next time it plays.
    private var known: [String: (version: FileVersion, result: LyricsResult)] = [:]

    public init(memory: (any LyricsMemory)?, userAgent: String, fetch: LyricsFetch? = nil) {
        self.memory = memory
        self.userAgent = userAgent
        self.fetch = fetch ?? Self.urlSessionFetch
    }

    /// The text of the song at `url`, looked up by `song` (the player's tags and length; the file's own tags and its
    /// name fill what those lack). `online` is the user's answer about lrclib.net (nil: not asked yet). Never throws.
    public func find(_ url: URL, song: SongInfo, online: Bool?) async -> LyricsResult {
        guard let version = FileVersion(url) else { return LyricsResult(.notFound) }
        if let remembered = known[url.path], remembered.version == version {
            return remembered.result
        }
        let tags = await LyricsTags.read(url)
        let local = Self.local(url, taggedText: tags.lyrics)
        if local?.lyrics?.isSynced == true, let local {
            return keep(local, url: url, version: version)
        }
        let query = LyricsQuery.make(
            title: song.title ?? tags.title, artist: song.artist ?? tags.artist, album: song.album ?? tags.album,
            duration: song.duration ?? tags.duration, url: url
        )
        var fromLRCLib = await recalled(url: url, version: version, query: query)
        if fromLRCLib == nil, let query {
            switch online {
            case nil:
                // Plain text found here shows; the question about lrclib.net waits for a song with none.
                return local ?? LyricsResult(.needsConsent)
            case true?:
                fromLRCLib = await ask(query, url: url, version: version)
            case false?:
                break
            }
        }
        // Synced text from lrclib.net beats plain text here; plain text here beats plain text from lrclib.net.
        let result: LyricsResult? = if fromLRCLib?.lyrics?.isSynced == true || fromLRCLib?.lyrics?.isInstrumental == true {
            fromLRCLib
        } else {
            local ?? (fromLRCLib?.state == .found ? fromLRCLib : nil)
        }
        if let result {
            return keep(result, url: url, version: version)
        }
        return fromLRCLib?.state == .unreachable ? LyricsResult(.unreachable) : LyricsResult(.notFound)
    }

    private func keep(_ result: LyricsResult, url: URL, version: FileVersion) -> LyricsResult {
        if result.state == .found {
            known[url.path] = (version, result)
        }
        return result
    }

    /// lrclib.net's earlier answer for this version of the file: a text always, a miss for a week and the same query.
    private func recalled(url: URL, version: FileVersion, query: LyricsQuery?) async -> LyricsResult? {
        guard let memory, let stored = await memory.recall(path: url.path, size: version.size, modified: version.modified) else {
            return nil
        }
        let fresh = stored.found
            || (stored.query == query?.key && Date().timeIntervalSince(stored.askedAt) < Self.retryMissAfter)
        guard fresh else { return nil }
        let record = LRCLibRecord(
            id: 0, trackName: nil, artistName: nil, albumName: nil, duration: nil, instrumental: stored.instrumental,
            plainLyrics: stored.plain, syncedLyrics: stored.synced
        )
        return record.lyrics.map { LyricsResult(.found, lyrics: $0, source: .lrcLib) } ?? LyricsResult(.notFound)
    }

    /// A `.lrc` beside the song, else the text in its tags (either may be synced or plain).
    private static func local(_ url: URL, taggedText: String?) -> LyricsResult? {
        var plain: LyricsResult?
        if let text = LyricsTags.readTextFile(url.deletingPathExtension().appendingPathExtension("lrc")),
           let fromFile = LRCParser.parse(text)
        {
            if fromFile.isSynced {
                return LyricsResult(.found, lyrics: fromFile, source: .file)
            }
            plain = LyricsResult(.found, lyrics: fromFile, source: .file)
        }
        if let fromTags = LRCParser.parse(taggedText), fromTags.isSynced || plain == nil {
            return LyricsResult(.found, lyrics: fromTags, source: .tags)
        }
        return plain
    }

    /// The exact lookup, then a search, a search by the first artist and a free-text search; the answer (or the miss)
    /// is kept in the library.
    private func ask(_ query: LyricsQuery, url: URL, version: FileVersion) async -> LyricsResult {
        var record: LRCLibRecord?
        do {
            if let exact = LRCLib.getURL(query) {
                let (data, status) = try await get(exact)
                if (200 ..< 300).contains(status) {
                    record = LRCLib.parseRecord(data)
                } else if status != 404 {
                    return LyricsResult(.unreachable)
                }
            }
            let searches: [(URL?, LyricsQuery)] = [
                (LRCLib.searchURL(query), query),
                (query.withFirstArtist.flatMap(LRCLib.searchURL), query.withFirstArtist ?? query),
                (LRCLib.looseSearchURL(query), query),
            ]
            for (address, asked) in searches where record?.lyrics == nil {
                guard let address else { continue }
                let (data, status) = try await get(address)
                guard (200 ..< 300).contains(status) else { return LyricsResult(.unreachable) }
                record = LRCLib.best(LRCLib.parseSearch(data), for: asked)
            }
        } catch {
            return LyricsResult(.unreachable)
        }
        guard !Task.isCancelled else { return LyricsResult(.unreachable) }
        let lyrics = record?.lyrics
        await memory?.remember(
            LyricsRecord(
                found: lyrics != nil, instrumental: lyrics != nil && record?.instrumental == true,
                synced: lyrics == nil ? nil : record?.syncedLyrics, plain: lyrics == nil ? nil : record?.plainLyrics,
                askedAt: Date(), query: query.key
            ),
            path: url.path, size: version.size, modified: version.modified
        )
        return lyrics.map { LyricsResult(.found, lyrics: $0, source: .lrcLib) } ?? LyricsResult(.notFound)
    }

    private func get(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return try await fetch(request)
    }

    private static let urlSessionFetch: LyricsFetch = { request in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// A file's size and modification time (milliseconds): a text kept for it holds while these stay.
struct FileVersion: Equatable {
    let size: Int64
    let modified: Int64

    init?(_ url: URL) {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]),
              values.isRegularFile == true, let size = values.fileSize, let date = values.contentModificationDate
        else { return nil }
        self.size = Int64(size)
        modified = Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}

import Foundation

/// A song's record at lrclib.net: its tags, length, and text (synced LRC, plain, or neither for an instrumental).
public struct LRCLibRecord: Equatable, Sendable {
    public let id: Int64
    public let trackName: String?
    public let artistName: String?
    public let albumName: String?
    public let duration: Double?
    public let instrumental: Bool
    public let plainLyrics: String?
    public let syncedLyrics: String?

    public init(
        id: Int64, trackName: String?, artistName: String?, albumName: String?, duration: Double?, instrumental: Bool,
        plainLyrics: String?, syncedLyrics: String?
    ) {
        self.id = id
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.duration = duration
        self.instrumental = instrumental
        self.plainLyrics = plainLyrics
        self.syncedLyrics = syncedLyrics
    }

    /// The text this record gives: synced first, else plain; nil when it has none.
    public var lyrics: SongLyrics? {
        if instrumental {
            return .instrumental
        }
        if let synced = LRCParser.parse(syncedLyrics), synced.isSynced {
            return synced
        }
        return LRCParser.parse(plainLyrics)
    }
}

/// lrclib.net (Windows W-137, D-133), a free open database of song texts: the addresses asked, the answers read, and
/// the choice among search results. Asked only for the song being played while Settings → Playback → Song Text is on.
public enum LRCLib {
    /// The site, as the credit under the text names it.
    public static let site = "lrclib.net"
    private static let api = "https://lrclib.net/api/"
    /// A record's length may differ from the song's by this much and still be the song (seconds).
    public static let durationSlack = 3.0

    /// The exact lookup (artist, title, album, length), or nil without an artist or for a file name.
    public static func getURL(_ query: LyricsQuery) -> URL? {
        guard let artist = query.artist, !query.fromFileName else { return nil }
        var parts = ["artist_name=" + escape(artist), "track_name=" + escape(query.title)]
        if let album = query.album {
            parts.append("album_name=" + escape(album))
        }
        if let duration = query.duration {
            parts.append("duration=" + String(Int(duration.rounded())))
        }
        return URL(string: api + "get?" + parts.joined(separator: "&"))
    }

    /// A search by title and artist; by both halves of a file name in one query (either may be the artist); or by the
    /// title alone.
    public static func searchURL(_ query: LyricsQuery) -> URL? {
        let tail = if let artist = query.artist {
            query.fromFileName
                ? "search?q=" + escape(artist + " " + query.bareTitle)
                : "search?track_name=" + escape(query.bareTitle) + "&artist_name=" + escape(artist)
        } else {
            "search?q=" + escape(query.bareTitle)
        }
        return URL(string: api + tail)
    }

    /// The last try for a song with tags (WIN-114): one free-text search by artist and title together. Nil for a file
    /// name (its search is already free text) or without an artist.
    public static func looseSearchURL(_ query: LyricsQuery) -> URL? {
        guard let artist = query.artist, !query.fromFileName else { return nil }
        return URL(string: api + "search?q=" + escape(artist + " " + query.bareTitle))
    }

    /// One record (the exact lookup's answer), or nil for anything else.
    public static func parseRecord(_ data: Data) -> LRCLibRecord? {
        (try? JSONSerialization.jsonObject(with: data)).flatMap(record)
    }

    /// The records of a search's answer (none for anything else).
    public static func parseSearch(_ data: Data) -> [LRCLibRecord] {
        ((try? JSONSerialization.jsonObject(with: data)) as? [Any])?.compactMap(record) ?? []
    }

    /// The search result that is this song: as long as it (when both lengths are known), of the same title and artist
    /// (for a file name, the halves either way round), synced text first, then the closest length; nil when none fits.
    public static func best(_ records: [LRCLibRecord], for query: LyricsQuery) -> LRCLibRecord? {
        let title = LyricsQuery.normalize(query.bareTitle)
        let artist = LyricsQuery.normalize(query.artist)
        // Without a length to compare, a search by title alone could be any song of that name.
        guard query.duration != nil || !artist.isEmpty else { return nil }
        let fitting = records.filter { record in
            guard record.instrumental || hasText(record.syncedLyrics) || hasText(record.plainLyrics) else { return false }
            if let duration = query.duration, let found = record.duration, abs(found - duration) > durationSlack {
                return false
            }
            return isThisSong(
                title: LyricsQuery.normalize(record.trackName), artist: LyricsQuery.normalize(record.artistName),
                wanted: (title, artist), eitherWay: query.fromFileName
            )
        }
        return fitting.enumerated().min { lhs, rhs in
            let left = (hasText(lhs.element.syncedLyrics) ? 0 : 1, distance(lhs.element, query), lhs.offset)
            let right = (hasText(rhs.element.syncedLyrics) ? 0 : 1, distance(rhs.element, query), rhs.offset)
            return left < right
        }?.element
    }

    /// The User-Agent lrclib.net asks clients for: the app's name, version and page.
    public static func userAgent(app: String, version: String, page: String) -> String {
        "\(app) \(version) (\(page))"
    }

    private static func distance(_ record: LRCLibRecord, _ query: LyricsQuery) -> Double {
        guard let duration = query.duration, let found = record.duration else { return 0 }
        return abs(found - duration)
    }

    /// One holds the other ("Song" and "Song (feat. X)", "Artist" and "Artist, Other").
    private static func isThisSong(title: String, artist: String, wanted: (title: String, artist: String), eitherWay: Bool) -> Bool {
        (same(title, wanted.title) && (wanted.artist.isEmpty || same(artist, wanted.artist)))
            || (eitherWay && !wanted.artist.isEmpty && same(title, wanted.artist) && same(artist, wanted.title))
    }

    private static func same(_ found: String, _ wanted: String) -> Bool {
        !found.isEmpty && !wanted.isEmpty && (found.contains(wanted) || wanted.contains(found))
    }

    private static func hasText(_ text: String?) -> Bool {
        !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func record(_ object: Any) -> LRCLibRecord? {
        guard let item = object as? [String: Any], let id = (item["id"] as? NSNumber)?.int64Value else { return nil }
        return LRCLibRecord(
            id: id, trackName: item["trackName"] as? String ?? item["name"] as? String,
            artistName: item["artistName"] as? String, albumName: item["albumName"] as? String,
            duration: (item["duration"] as? NSNumber)?.doubleValue, instrumental: item["instrumental"] as? Bool ?? false,
            plainLyrics: item["plainLyrics"] as? String, syncedLyrics: item["syncedLyrics"] as? String
        )
    }

    private static func escape(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

import Foundation

/// What a song's text is looked up by (Windows W-137, WIN-109): its title, artist and album from the tags, or the two
/// halves of "A - B" read from the file name (download sites name files "Artist - Title" as well as "Title - Artist",
/// so either order may match), and its length in seconds.
public struct LyricsQuery: Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var album: String?
    public var duration: Double?
    /// Read from the file name: which half is the artist is not known.
    public var fromFileName: Bool

    /// Raised when the lookup or the matching changes, so misses of the old one are asked again.
    private static let keyVersion = 2

    public init(title: String, artist: String? = nil, album: String? = nil, duration: Double? = nil, fromFileName: Bool = false) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.fromFileName = fromFileName
    }

    /// The query for a song, or nil when not even a title can be told.
    public static func make(title: String?, artist: String?, album: String?, duration: Double?, url: URL) -> LyricsQuery? {
        let length = duration.flatMap { $0 > 0 ? $0 : nil }
        if let tagged = clean(title) {
            return LyricsQuery(title: tagged, artist: clean(artist), album: clean(album), duration: length)
        }
        var name = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
        // "spotifydown.com - promise", "SpotiDownloader.com - Title - Artist", "High_spotdown.org": the site goes.
        name = TextPattern.replace(Pattern.emptyBrackets, in: TextPattern.replace(Pattern.site, in: name, with: " "), with: " ")
        name = TextPattern.replace(Pattern.dash, in: " " + name + " ", with: " - ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—"))
        name = TextPattern.replace(Pattern.trackNumber, in: name)
        if let (first, second) = TextPattern.splitOnce(Pattern.dash, name), let artistPart = clean(first),
           let titlePart = clean(second)
        {
            return LyricsQuery(title: titlePart, artist: artistPart, album: clean(album), duration: length, fromFileName: true)
        }
        return clean(name).map { LyricsQuery(title: $0, artist: clean(artist), album: clean(album), duration: length, fromFileName: true) }
    }

    /// The title without what video sites and featurings add (official video, lyrics, HD, feat. …), for searching.
    public var bareTitle: String {
        let bare = Self.collapse(TextPattern.replace(Pattern.decoration, in: title))
        return bare.isEmpty ? title : bare
    }

    /// The same query by the first of several artists ("shortomi, STOPBAN", "A & B", "A feat. B"), which lrclib.net
    /// often lists alone; nil with one artist.
    public var withFirstArtist: LyricsQuery? {
        guard let artist, let (first, _) = TextPattern.splitOnce(Pattern.artists, artist), let one = Self.clean(first) else {
            return nil
        }
        var copy = self
        copy.artist = one
        return copy
    }

    /// What the query asks, compared to tell whether a miss kept in the library was asked by the same query.
    public var key: String {
        [
            String(Self.keyVersion), Self.normalize(title), Self.normalize(artist), Self.normalize(album),
            duration.map { String(Int($0.rounded())) } ?? "", fromFileName ? "file" : "tags",
        ].joined(separator: "|")
    }

    /// Text compared without case, punctuation, accents and the difference between ё and е.
    public static func normalize(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "" }
        var result = ""
        for scalar in text.decomposedStringWithCanonicalMapping.unicodeScalars {
            if scalar.properties.generalCategory == .nonspacingMark {
                continue
            }
            if CharacterSet.alphanumerics.contains(scalar) {
                result += String(scalar).lowercased()
            } else if !result.isEmpty, !result.hasSuffix(" ") {
                result += " "
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let collapsed = collapse(text)
        return collapsed.isEmpty ? nil : collapsed
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private enum Pattern {
        static let trackNumber = #"^\s*\d{1,3}(\s*[-._)]\s*|\s+)(?=\D)"#
        static let dash = #"\s+[-–—]\s+"#
        /// A web address in a file name ("spotifydown.com", "www.site.ru").
        static let site = #"(?<![\w.])(?:www\.)?[a-z0-9-]+(?:\.[a-z0-9-]+)*\."#
            + #"(?:com|net|org|ru|io|me|cc|to|co|info|xyz|app|site|online|fm|su|biz|top|pro|club|live|tv|link|space|store|fun)(?![\w.])"#
        static let artists = #"\s*(?:[,;&]|\s(?:feat\.?|ft\.?|featuring|x|and|и)\s)\s*"#
        static let emptyBrackets = #"[\(\[\{]\s*[\)\]\}]"#
        static let decoration = #"\s*[\(\[][^\)\]]*\b(official|video|audio|lyrics?|visuali[sz]er|remaster(ed)?|hd|hq|4k|mv|clip|"#
            + #"клип|текст|премьера|music video|feat|ft|featuring|prod)\b[^\)\]]*[\)\]]"#
    }
}

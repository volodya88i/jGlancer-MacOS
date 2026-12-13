import AVFoundation
import Foundation

/// What a song file says of itself: title, artist, album, length and the text in its tags (iTunes `©lyr`, ID3 `USLT`,
/// Vorbis `LYRICS` / `UNSYNCEDLYRICS`), read through AVFoundation; and `.lrc` files as text.
enum LyricsTags {
    struct Tags: Sendable {
        var title: String?
        var artist: String?
        var album: String?
        var duration: Double?
        var lyrics: String?
    }

    static func read(_ url: URL) async -> Tags {
        let asset = AVURLAsset(url: url)
        var tags = Tags()
        if let lyrics = try? await asset.load(.lyrics), !lyrics.isEmpty {
            tags.lyrics = lyrics
        }
        if let duration = try? await asset.load(.duration), duration.isNumeric, duration.seconds > 0 {
            tags.duration = duration.seconds
        }
        var items = await (try? asset.load(.commonMetadata)) ?? []
        for format in await (try? asset.load(.availableMetadataFormats)) ?? [] {
            await items += (try? asset.loadMetadata(for: format)) ?? []
        }
        for item in items {
            let value = try? await item.load(.stringValue)
            guard let value, !value.isEmpty else { continue }
            switch item.commonKey {
            case .commonKeyTitle?: tags.title = tags.title ?? value
            case .commonKeyArtist?: tags.artist = tags.artist ?? value
            case .commonKeyAlbumName?: tags.album = tags.album ?? value
            default:
                if tags.lyrics == nil, isLyrics(item) {
                    tags.lyrics = value
                }
            }
        }
        return tags
    }

    private static func isLyrics(_ item: AVMetadataItem) -> Bool {
        if item.identifier == .iTunesMetadataLyrics || item.identifier == .id3MetadataUnsynchronizedLyric {
            return true
        }
        let key = (item.key as? String)?.uppercased() ?? ""
        return key == "LYRICS" || key == "UNSYNCEDLYRICS" || key == "USLT"
    }

    /// A text file as UTF-8 (or UTF-16 with a byte order mark), else in the Cyrillic Windows code page older LRC files
    /// use; nil over 1 MB or unreadable.
    static func readTextFile(_ url: URL) -> String? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1 << 20,
              let data = try? Data(contentsOf: url)
        else { return nil }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        return String(data: data, encoding: .windowsCP1251) ?? String(data: data, encoding: .isoLatin1)
    }
}

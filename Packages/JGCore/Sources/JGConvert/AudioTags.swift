import AVFoundation
import Foundation

/// A file's title, artist, album, date and genre (and, for MPEG-4, its other common items and cover), carried into
/// the converted file.
struct AudioTags {
    var title: String?
    var artist: String?
    var album: String?
    var date: String?
    var genre: String?

    /// The common items as written into MPEG-4 files (AVAssetWriter maps them to iTunes tags).
    let items: [AVMetadataItem]

    init(asset: AVAsset) async {
        let common = await (try? asset.load(.commonMetadata)) ?? []
        func text(_ key: AVMetadataKey) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: common, withKey: key, keySpace: .common).first else { return nil }
            return try? await item.load(.stringValue)
        }
        title = await text(.commonKeyTitle)
        artist = await text(.commonKeyArtist)
        album = await text(.commonKeyAlbumName)
        date = await text(.commonKeyCreationDate)
        genre = await text(.commonKeyType)
        var copies: [AVMetadataItem] = []
        for item in common {
            guard let key = item.commonKey, let value = try? await item.load(.value) else { continue }
            let copy = AVMutableMetadataItem()
            copy.keySpace = .common
            copy.key = key.rawValue as NSString
            copy.value = value
            copy.dataType = item.dataType
            copies.append(copy)
        }
        items = copies
    }

    /// Vorbis comments (FLAC and Opus): "TITLE=…".
    var vorbisComments: [String] {
        [("TITLE", title), ("ARTIST", artist), ("ALBUM", album), ("DATE", date), ("GENRE", genre)]
            .compactMap { name, value in value.flatMap { $0.isEmpty ? nil : "\(name)=\($0)" } }
    }
}

/// Puts a VORBIS_COMMENT block into a FLAC file Core Audio wrote (it writes none): after STREAMINFO, the rest of the
/// file unchanged.
enum FLACTags {
    static func insert(_ comments: [String], vendor: String, into url: URL) throws {
        guard !comments.isEmpty else { return }
        var data = try Data(contentsOf: url)
        guard data.count > 42, data.prefix(4) == Data("fLaC".utf8) else { throw ConvertError.failed }
        // Walk the metadata blocks to the last one; the new block goes after it and takes over the "last" flag.
        var offset = 4
        var isLast = false
        var lastHeader = 4
        while !isLast, offset + 4 <= data.count {
            let header = data[data.startIndex + offset]
            isLast = header & 0x80 != 0
            let length = Int(data[data.startIndex + offset + 1]) << 16 | Int(data[data.startIndex + offset + 2]) << 8
                | Int(data[data.startIndex + offset + 3])
            lastHeader = offset
            offset += 4 + length
        }
        guard isLast, offset <= data.count else { throw ConvertError.failed }
        let body = VorbisComment.body(vendor: vendor, comments: comments)
        var block = Data([0x80 | 4, UInt8(body.count >> 16 & 0xFF), UInt8(body.count >> 8 & 0xFF), UInt8(body.count & 0xFF)])
        block.append(body)
        data[data.startIndex + lastHeader] &= 0x7F
        data.insert(contentsOf: block, at: data.startIndex + offset)
        try data.write(to: url, options: .atomic)
    }
}

/// The Vorbis comment structure shared by FLAC and Opus: little-endian lengths, the vendor, then the comments.
enum VorbisComment {
    static func body(vendor: String, comments: [String]) -> Data {
        var data = Data()
        func append(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let vendorBytes = Data(vendor.utf8)
        append(UInt32(vendorBytes.count))
        data.append(vendorBytes)
        append(UInt32(comments.count))
        for comment in comments {
            let bytes = Data(comment.utf8)
            append(UInt32(bytes.count))
            data.append(bytes)
        }
        return data
    }
}

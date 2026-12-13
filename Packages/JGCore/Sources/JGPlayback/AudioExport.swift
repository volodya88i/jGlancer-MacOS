import AVFoundation
import Foundation

/// One audio track of a video, as Export Audio lists it (WIN-079).
public struct AudioTrackInfo: Identifiable, Equatable, Sendable {
    public let id: CMPersistentTrackID
    /// Its number among the file's audio tracks, from 1.
    public let number: Int
    /// The ISO 639-2 language the file gives it ("eng"), when it gives one.
    public let language: String?
    /// The track's own title ("Commentary"), when it has one.
    public let title: String?
    /// The codec, short ("aac", "alac", "pcm", "flac", "ac3", "eac3", "opus", "mp3").
    public let codec: String
    public let channels: Int
    /// The track the file plays by default (its enabled one).
    public let isDefault: Bool

    public init(
        id: CMPersistentTrackID, number: Int, language: String?, title: String?, codec: String, channels: Int, isDefault: Bool
    ) {
        self.id = id
        self.number = number
        self.language = language
        self.title = title
        self.codec = codec
        self.channels = channels
        self.isDefault = isDefault
    }
}

/// The file formats Export Audio writes.
public enum AudioExportFormat: String, CaseIterable, Codable, Sendable {
    /// AAC, or Apple Lossless for a lossless track.
    case m4a
    /// PCM at the track's depth.
    case wav
    case flac

    public var fileExtension: String {
        rawValue
    }
}

/// Export Audio (WIN-079): a video's audio tracks, each saved whole as its own file.
public enum AudioExport {
    /// The video's audio tracks, in file order.
    public static func tracks(of video: URL) async throws -> [AudioTrackInfo] {
        let tracks = try await AVURLAsset(url: video).loadTracks(withMediaType: .audio)
        var infos: [AudioTrackInfo] = []
        for (index, track) in tracks.enumerated() {
            let (language, enabled, descriptions, metadata) = try await track.load(
                .languageCode, .isEnabled, .formatDescriptions, .metadata
            )
            let basic = descriptions.first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
            await infos.append(AudioTrackInfo(
                id: track.trackID, number: index + 1,
                language: language.flatMap { $0.isEmpty || $0 == "und" ? nil : $0 },
                title: title(in: metadata),
                codec: codecName(basic?.mFormatID ?? 0),
                channels: Int(basic?.mChannelsPerFrame ?? 0),
                isDefault: enabled
            ))
        }
        return infos
    }

    /// The tracks ticked when the window opens: the default one, else the first.
    public static func initiallyTicked(_ tracks: [AudioTrackInfo]) -> Set<CMPersistentTrackID> {
        (tracks.first(where: \.isDefault) ?? tracks.first).map { [$0.id] } ?? []
    }

    /// "Film.m4a" for a video's only track; with several, "Film - Audio 2 (eng, Commentary).m4a" (the track's language
    /// and title when the file has them). Characters a file name can't hold become "_".
    public static func fileName(video: URL, track: AudioTrackInfo, trackCount: Int, format: AudioExportFormat) -> String {
        let base = video.deletingPathExtension().lastPathComponent
        guard trackCount > 1 else { return "\(base).\(format.fileExtension)" }
        let details = [track.language, track.title].compactMap(\.self).filter { !$0.isEmpty }
        let suffix = details.isEmpty ? "" : " (\(details.joined(separator: ", ")))"
        let name = "\(base) - Audio \(track.number)\(suffix)"
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return "\(name).\(format.fileExtension)"
    }

    /// Writes the whole track into `folder` under `fileName`, or "Name 2.ext"… when that is taken (nothing is
    /// replaced), through a temporary file. Streams: a film's sound is never held in memory. Returns the new file.
    public static func save(
        video: URL, track: CMPersistentTrackID, as fileName: String, into folder: URL
    ) async throws -> URL {
        let files = FileManager.default
        let temporary = files.temporaryDirectory.appendingPathComponent("jGlancer-audio-\(UUID().uuidString)")
        try files.createDirectory(at: temporary, withIntermediateDirectories: true)
        // Only the temporary folder this call made is removed.
        defer { try? files.removeItem(at: temporary) }
        let written = temporary.appendingPathComponent(fileName)
        var request = SegmentExportRequest(source: video, kind: .audio, range: 0 ... 1)
        request.isWhole = true
        try await AudioSegmentWriter(request: request, url: written, wholeTrack: track).write()
        let target = SegmentExporter.vacant(folder.appendingPathComponent(fileName))
        try files.moveItem(at: written, to: target)
        return target
    }

    private static func title(in metadata: [AVMetadataItem]) async -> String? {
        let identifiers: [AVMetadataIdentifier] = [.quickTimeUserDataTrackName, .commonIdentifierTitle, .quickTimeMetadataTitle]
        for identifier in identifiers {
            if let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first,
               let value = try? await item.load(.stringValue), !value.isEmpty
            {
                return value
            }
        }
        return nil
    }

    private static func codecName(_ id: AudioFormatID) -> String {
        switch id {
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEG4AAC_LD: "aac"
        case kAudioFormatAppleLossless: "alac"
        case kAudioFormatLinearPCM: "pcm"
        case kAudioFormatFLAC: "flac"
        case kAudioFormatAC3: "ac3"
        case kAudioFormatEnhancedAC3: "eac3"
        case kAudioFormatOpus: "opus"
        case kAudioFormatMPEGLayer3: "mp3"
        default: "audio"
        }
    }
}

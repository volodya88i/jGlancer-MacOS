import Foundation
import JGModel

/// How much a lossy format may give up: High, Medium or Small.
public enum ConvertQuality: String, CaseIterable, Codable, Sendable {
    case high
    case medium
    case small
}

/// What photos become (WIN-091; the Mac has HEIC in place of WebP, D-133).
public enum PhotoConvertFormat: String, CaseIterable, Codable, Sendable {
    case jpeg
    case heic
    case avif
    case png
    case tiff

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .heic: "heic"
        case .avif: "avif"
        case .png: "png"
        case .tiff: "tif"
        }
    }

    var typeIdentifier: String {
        switch self {
        case .jpeg: "public.jpeg"
        case .heic: "public.heic"
        case .avif: "public.avif"
        case .png: "public.png"
        case .tiff: "public.tiff"
        }
    }

    /// JPEG, HEIC and AVIF take a quality; PNG and TIFF are lossless.
    public var hasQuality: Bool {
        self == .jpeg || self == .heic || self == .avif
    }

    /// The date taken, the camera and (unless removed) the location go along.
    public var keepsCameraDetails: Bool {
        self == .jpeg || self == .heic || self == .tiff
    }
}

/// What videos become: MP4 in H.264 or HEVC, or their first sound track alone (in the audio format).
public enum VideoConvertFormat: String, CaseIterable, Codable, Sendable {
    case h264
    case hevc
    case soundOnly
}

/// What songs (and videos' sound, with Sound Only) become.
public enum AudioConvertFormat: String, CaseIterable, Codable, Sendable {
    /// AAC.
    case m4a
    /// Apple Lossless, in an `.m4a` file.
    case alac
    case flac
    case opus
    case wav

    public var fileExtension: String {
        switch self {
        case .m4a, .alac: "m4a"
        case .flac: "flac"
        case .opus: "opus"
        case .wav: "wav"
        }
    }

    public var isLossless: Bool {
        self == .alac || self == .flac || self == .wav
    }
}

/// Everything the Convert window asks (remembered between uses).
public struct ConvertChoice: Codable, Equatable, Sendable {
    public var photoFormat = PhotoConvertFormat.jpeg
    public var photoQuality = ConvertQuality.high
    /// The longest side in pixels; nil keeps the photo's own. Never enlarged.
    public var photoSize: Int?
    /// JPEG, HEIC and TIFF leave the GPS details out.
    public var removesLocation = false
    public var videoFormat = VideoConvertFormat.h264
    public var videoQuality = ConvertQuality.high
    /// The shorter side in pixels; nil keeps the video's own. Never enlarged.
    public var videoSize: Int?
    public var audioFormat = AudioConvertFormat.m4a
    public var audioQuality = ConvertQuality.high

    /// The longest sides offered for photos.
    public static let photoSizes = [3840, 2560, 1920, 1280]
    /// The shorter sides offered for videos (2160p…480p).
    public static let videoSizes = [2160, 1440, 1080, 720, 480]

    public init() {}

    /// The new file's extension for a file of `kind`.
    public func fileExtension(for kind: MediaKind) -> String {
        switch kind {
        case .photo: photoFormat.fileExtension
        case .video: videoFormat == .soundOnly ? audioFormat.fileExtension : "mp4"
        case .audio: audioFormat.fileExtension
        }
    }

    /// Missing or unknown values (an older or newer app) keep their defaults.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ConvertChoice()
        photoFormat = (try? container.decodeIfPresent(PhotoConvertFormat.self, forKey: .photoFormat)) ?? defaults.photoFormat
        photoQuality = (try? container.decodeIfPresent(ConvertQuality.self, forKey: .photoQuality)) ?? defaults.photoQuality
        photoSize = try? container.decodeIfPresent(Int.self, forKey: .photoSize)
        removesLocation = (try? container.decodeIfPresent(Bool.self, forKey: .removesLocation)) ?? defaults.removesLocation
        videoFormat = (try? container.decodeIfPresent(VideoConvertFormat.self, forKey: .videoFormat)) ?? defaults.videoFormat
        videoQuality = (try? container.decodeIfPresent(ConvertQuality.self, forKey: .videoQuality)) ?? defaults.videoQuality
        videoSize = try? container.decodeIfPresent(Int.self, forKey: .videoSize)
        audioFormat = (try? container.decodeIfPresent(AudioConvertFormat.self, forKey: .audioFormat)) ?? defaults.audioFormat
        audioQuality = (try? container.decodeIfPresent(ConvertQuality.self, forKey: .audioQuality)) ?? defaults.audioQuality
    }
}

/// Why a file could not be converted.
public enum ConvertError: Error, Sendable {
    /// The file can't be read or decoded.
    case unreadable
    /// A video converted to Sound Only, or a song, without an audio track.
    case noSound
    /// The system has no encoder for the format.
    case unsupported
    case failed
}

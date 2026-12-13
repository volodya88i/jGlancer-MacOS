import CoreGraphics
import Foundation

/// The numbers behind each choice: qualities, bit rates and sizes (as Windows `Conversions`, WIN-091).
public enum ConvertSettings {
    /// ImageIO's lossy compression quality.
    public static func photoQuality(_ quality: ConvertQuality, _ format: PhotoConvertFormat) -> Double {
        switch (format, quality) {
        case (.avif, .high): 0.85
        case (.avif, .medium): 0.72
        case (.avif, .small): 0.6
        case (_, .high): 0.93
        case (_, .medium): 0.85
        case (_, .small): 0.75
        }
    }

    /// At most what AAC takes at this rate and channel count (about 3 bits a sample: 44.1 kHz stereo 264 kbit/s,
    /// 8 kHz mono 24).
    public static func aacBitRate(_ wanted: Int, sampleRate: Double, channels: Int) -> Int {
        min(wanted, Int(3 * min(sampleRate, 48000) * Double(channels)))
    }

    /// AAC for songs and Sound Only.
    public static func aacBitRate(_ quality: ConvertQuality) -> Int {
        switch quality {
        case .high: 256_000
        case .medium: 192_000
        case .small: 128_000
        }
    }

    public static func opusBitRate(_ quality: ConvertQuality) -> Int {
        switch quality {
        case .high: 192_000
        case .medium: 128_000
        case .small: 96000
        }
    }

    /// AAC beside a video's picture.
    public static func videoAudioBitRate(_ quality: ConvertQuality) -> Int {
        switch quality {
        case .high: 192_000
        case .medium: 160_000
        case .small: 128_000
        }
    }

    /// Bits per pixel and frame, × 0.6 for HEVC; never above the source's own rate (when known), never below
    /// 200 kbit/s.
    public static func videoBitRate(
        size: CGSize, framesPerSecond: Double, format: VideoConvertFormat, quality: ConvertQuality, sourceBitRate: Double
    ) -> Int {
        let bitsPerPixel = switch quality {
        case .high: 0.10
        case .medium: 0.065
        case .small: 0.04
        }
        let fps = framesPerSecond > 0 ? framesPerSecond : 30
        var rate = bitsPerPixel * size.width * size.height * fps * (format == .hevc ? 0.6 : 1)
        if sourceBitRate > 0 {
            rate = min(rate, sourceBitRate)
        }
        return Int(max(rate, 200_000))
    }

    /// The picture's size with its shorter side at most `shorterSide` (never enlarged), both sides even.
    public static func videoSize(_ upright: CGSize, shorterSide: Int?) -> CGSize {
        let shorter = min(upright.width, upright.height)
        let scale = shorterSide.map { min(CGFloat($0) / max(shorter, 1), 1) } ?? 1
        func even(_ value: CGFloat) -> CGFloat {
            max(2, (value * scale / 2).rounded() * 2)
        }
        return CGSize(width: even(upright.width), height: even(upright.height))
    }
}

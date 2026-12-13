import AVFoundation
import Foundation

/// Videos to MP4 (index at the front): the picture upright, scaled (never enlarged, even sizes), in H.264 or HEVC
/// by VideoToolbox (the hardware encoder on Apple silicon) at a rate from `ConvertSettings`; the first sound track as
/// AAC, at most stereo; the file's tags kept; subtitles and other tracks left out.
enum VideoConverter {
    static func convert(
        _ source: URL, to url: URL, choice: ConvertChoice, progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source)
        guard let picture = try await asset.loadTracks(withMediaType: .video).first else { throw ConvertError.unreadable }
        let duration = try await asset.load(.duration)
        let (natural, transform, frameRate, dataRate) = try await picture.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate
        )
        let turned = CGRect(origin: .zero, size: natural).applying(transform)
        let size = ConvertSettings.videoSize(CGSize(width: abs(turned.width), height: abs(turned.height)), shorterSide: choice.videoSize)
        let fps = frameRate > 0 ? Double(frameRate) : 30
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderVideoCompositionOutput(
            videoTracks: [picture],
            videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        )
        let scale = size.width / max(abs(turned.width), 1)
        let upright = transform.concatenating(CGAffineTransform(translationX: -turned.minX, y: -turned.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        frames.videoComposition = composition(picture, transform: upright, size: size, fps: fps, duration: duration)
        reader.add(frames)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let bitRate = ConvertSettings.videoBitRate(
            size: size, framesPerSecond: fps, format: choice.videoFormat, quality: choice.videoQuality, sourceBitRate: Double(dataRate)
        )
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: choice.videoFormat == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate, AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
            ],
        ])
        video.expectsMediaDataInRealTime = false
        writer.add(video)
        var lanes: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(frames, video)]
        if let sound = try await soundLane(asset, reader, writer, quality: choice.videoQuality) {
            lanes.append(sound)
        }
        writer.metadata = await AudioTags(asset: asset).items
        try await MediaPump(reader: reader, writer: writer, lanes: lanes, duration: duration.seconds, progress: progress).run()
    }

    /// The first sound track as AAC, at most stereo; nil for a silent video.
    private static func soundLane(
        _ asset: AVAsset, _ reader: AVAssetReader, _ writer: AVAssetWriter, quality: ConvertQuality
    ) async throws -> (AVAssetReaderOutput, AVAssetWriterInput)? {
        guard let sound = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let shape = try await TrackShape(track: sound)
        let rate = min(shape.sampleRate, 48000)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [sound], audioSettings: shape.pcm(rate: rate))
        reader.add(output)
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: shape.channels,
            AVEncoderBitRateKey: ConvertSettings.aacBitRate(
                ConvertSettings.videoAudioBitRate(quality), sampleRate: rate, channels: shape.channels
            ),
        ])
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        return (output, input)
    }

    /// The track drawn through `transform` (upright and scaled) into `size`.
    private static func composition(
        _ track: AVAssetTrack, transform: CGAffineTransform, size: CGSize, fps: Double, duration: CMTime
    ) -> AVVideoComposition {
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(transform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.renderSize = size
        composition.frameDuration = CMTime(seconds: 1 / fps, preferredTimescale: 600_000)
        composition.instructions = [instruction]
        return composition
    }
}

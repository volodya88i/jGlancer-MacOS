import AVFoundation
import Foundation

/// Songs, and videos' sound with Sound Only: the first audio track as AAC or Apple Lossless (MPEG-4, tags and cover
/// kept), FLAC (tags kept), Opus in Ogg (tags kept) or WAV, at most stereo. Streams: nothing is held in memory.
enum AudioConverter {
    /// The encoder named in Opus and FLAC files.
    static let vendor = "Apple Core Audio"

    /// The track being converted and where it goes.
    struct Job {
        let asset: AVAsset
        let track: AVAssetTrack
        let shape: TrackShape
        let url: URL
        let duration: Double
        let progress: @Sendable (Double) -> Void
    }

    static func convert(
        _ source: URL, to url: URL, format: AudioConvertFormat, quality: ConvertQuality,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw ConvertError.noSound }
        let job = try await Job(
            asset: asset, track: track, shape: TrackShape(track: track), url: url,
            duration: track.load(.timeRange).duration.seconds, progress: progress
        )
        let tags = await AudioTags(asset: asset)
        switch format {
        case .m4a, .alac:
            try await writeMPEG4(job, tags, lossless: format == .alac, quality: quality)
        case .flac, .wav:
            try writeFile(job, flac: format == .flac)
            if format == .flac {
                try FLACTags.insert(tags.vorbisComments, vendor: vendor, into: url)
            }
        case .opus:
            try OpusFileWriter(job: job).write(bitRate: ConvertSettings.opusBitRate(quality), tags: tags)
        }
    }

    private static func writeMPEG4(_ job: Job, _ tags: AudioTags, lossless: Bool, quality: ConvertQuality) async throws {
        let shape = job.shape
        let rate = lossless ? shape.sampleRate : min(shape.sampleRate, 48000)
        let reader = try AVAssetReader(asset: job.asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [job.track], audioSettings: shape.pcm(rate: rate))
        reader.add(output)
        let writer = try AVAssetWriter(outputURL: job.url, fileType: .m4a)
        let settings: [String: Any] = lossless
            ? [AVFormatIDKey: kAudioFormatAppleLossless, AVEncoderBitDepthHintKey: shape.bitDepth == 16 ? 16 : 24]
            : [AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: ConvertSettings.aacBitRate(
                ConvertSettings.aacBitRate(quality), sampleRate: rate, channels: shape.channels
            )]
        let input = AVAssetWriterInput(
            mediaType: .audio,
            outputSettings: settings.merging([AVSampleRateKey: rate, AVNumberOfChannelsKey: shape.channels]) { $1 }
        )
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        writer.metadata = tags.items
        try await MediaPump(
            reader: reader, writer: writer, lanes: [(output, input)], duration: job.duration, progress: job.progress
        ).run()
    }

    /// FLAC and WAV through `AVAudioFile` (PCM at the track's depth: float stays float in WAV).
    private static func writeFile(_ job: Job, flac: Bool) throws {
        let shape = job.shape
        let reader = try AVAssetReader(asset: job.asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [job.track], audioSettings: shape.pcm(rate: shape.sampleRate))
        reader.add(output)
        let common: [String: Any] = [AVSampleRateKey: shape.sampleRate, AVNumberOfChannelsKey: shape.channels]
        let settings: [String: Any] = flac
            ? [AVFormatIDKey: kAudioFormatFLAC, AVEncoderBitDepthHintKey: min(shape.bitDepth, 24)]
            : [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: shape.bitDepth, AVLinearPCMIsFloatKey: shape.isFloat,
               AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        let file = try AVAudioFile(
            forWriting: job.url, settings: common.merging(settings) { $1 }, commonFormat: .pcmFormatFloat32, interleaved: true
        )
        guard reader.startReading() else { throw reader.error ?? ConvertError.unreadable }
        defer { reader.cancelReading() }
        var written = 0.0
        var reported = 0.0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let pcm = try shape.buffer(from: sample, format: file.processingFormat)
            try file.write(from: pcm)
            written += Double(pcm.frameLength) / shape.sampleRate
            if job.duration > 0, written / job.duration - reported >= 0.01 {
                reported = min(written / job.duration, 1)
                job.progress(reported)
            }
        }
        guard reader.status != .failed else { throw reader.error ?? ConvertError.unreadable }
        if #available(macOS 15, *) {
            file.close()
        }
    }
}

/// What the track is: rate, channels (at most two), depth and whether its samples are float.
struct TrackShape {
    let sampleRate: Double
    let channels: Int
    let bitDepth: Int
    let isFloat: Bool

    init(track: AVAssetTrack) async throws {
        let description = try await track.load(.formatDescriptions).first
        let basic = description.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
        let id = basic?.mFormatID ?? kAudioFormatMPEG4AAC
        sampleRate = basic.map(\.mSampleRate).flatMap { $0 > 0 ? $0 : nil } ?? 44100
        channels = min(max(Int(basic?.mChannelsPerFrame ?? 2), 1), 2)
        isFloat = id == kAudioFormatLinearPCM && (basic?.mFormatFlags ?? 0) & kAudioFormatFlagIsFloat != 0
        // PCM states its bits; ALAC and FLAC flag the source depth (1 = 16 bit); lossy sources decode to float: 24.
        bitDepth = switch id {
        case kAudioFormatLinearPCM: isFloat ? 32 : (basic?.mBitsPerChannel ?? 16) <= 16 ? 16 : 24
        case kAudioFormatAppleLossless, kAudioFormatFLAC: basic?.mFormatFlags == 1 ? 16 : 24
        default: 24
        }
    }

    /// Interleaved float at `rate`.
    func pcm(rate: Double) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: rate, AVNumberOfChannelsKey: channels,
        ]
    }

    func buffer(from sample: CMSampleBuffer, format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let count = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(count, 1)) else { throw ConvertError.failed }
        pcm.frameLength = count
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: pcm.mutableAudioBufferList)
        guard status == noErr else { throw ConvertError.failed }
        return pcm
    }
}

/// Opus: the track resampled to 48 kHz, encoded by Core Audio in 20 ms packets, written to Ogg.
private struct OpusFileWriter {
    let job: AudioConverter.Job

    func write(bitRate: Int, tags: AudioTags) throws {
        let shape = job.shape
        let reader = try AVAssetReader(asset: job.asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [job.track], audioSettings: shape.pcm(rate: 48000))
        reader.add(output)
        guard let input = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48000,
            channels: AVAudioChannelCount(shape.channels),
            interleaved: true
        )
        else { throw ConvertError.failed }
        var opus = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 960,
            mBytesPerFrame: 0, mChannelsPerFrame: UInt32(shape.channels), mBitsPerChannel: 0, mReserved: 0
        )
        guard let encoded = AVAudioFormat(streamDescription: &opus), let converter = AVAudioConverter(from: input, to: encoded) else {
            throw ConvertError.unsupported
        }
        converter.bitRate = bitRate
        let preSkip = converter.primeInfo.leadingFrames > 0 ? Int(converter.primeInfo.leadingFrames) : 312
        let ogg = try OggOpusWriter(
            url: job.url, channels: shape.channels, preSkip: preSkip, inputRate: Int(shape.sampleRate), vendor: AudioConverter.vendor,
            comments: tags.vorbisComments
        )
        guard reader.startReading() else { throw reader.error ?? ConvertError.unreadable }
        defer { reader.cancelReading() }
        let feed = PCMFeed(output: output, shape: shape, format: input)
        var reported = 0.0
        while true {
            try Task.checkCancellation()
            let packets = AVAudioCompressedBuffer(format: encoded, packetCapacity: 32, maximumPacketSize: converter.maximumOutputPacketSize)
            var failure: NSError?
            let status = converter.convert(to: packets, error: &failure) { _, state in feed.next(state) }
            if status == .error {
                throw failure ?? ConvertError.failed
            }
            try write(packets, to: ogg)
            if job.duration > 0, feed.seconds / job.duration - reported >= 0.01 {
                reported = min(feed.seconds / job.duration, 1)
                job.progress(reported)
            }
            if status == .endOfStream || (feed.isDrained && packets.packetCount == 0) {
                break
            }
        }
        guard reader.status != .failed, !feed.failed else { throw reader.error ?? ConvertError.unreadable }
        try ogg.finish(granule: Int64(preSkip) + feed.frames)
    }

    private func write(_ packets: AVAudioCompressedBuffer, to ogg: OggOpusWriter) throws {
        guard let descriptions = packets.packetDescriptions else { return }
        let bytes = packets.data.assumingMemoryBound(to: UInt8.self)
        for index in 0 ..< Int(packets.packetCount) {
            let description = descriptions[index]
            let packet = Data(bytes: bytes + Int(description.mStartOffset), count: Int(description.mDataByteSize))
            try ogg.append(packet, frames: 960)
        }
    }
}

/// Hands the converter one decoded buffer at a time.
private final class PCMFeed {
    let output: AVAssetReaderOutput
    let shape: TrackShape
    let format: AVAudioFormat
    private(set) var frames: Int64 = 0
    private(set) var isDrained = false
    private(set) var failed = false

    var seconds: Double {
        Double(frames) / 48000
    }

    init(output: AVAssetReaderOutput, shape: TrackShape, format: AVAudioFormat) {
        self.output = output
        self.shape = shape
        self.format = format
    }

    func next(_ state: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        guard !isDrained, let sample = output.copyNextSampleBuffer() else {
            isDrained = true
            state.pointee = .endOfStream
            return nil
        }
        guard let pcm = try? shape.buffer(from: sample, format: format) else {
            failed = true
            isDrained = true
            state.pointee = .endOfStream
            return nil
        }
        frames += Int64(pcm.frameLength)
        state.pointee = .haveData
        return pcm
    }
}

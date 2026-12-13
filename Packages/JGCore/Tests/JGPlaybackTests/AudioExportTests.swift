import AVFoundation
import Foundation
import JGTestSupport
import Testing
@testable import JGPlayback

struct AudioExportTests {
    @Test func namesTheFileByTheTrackWhenThereAreSeveral() {
        let video = URL(fileURLWithPath: "/m/Film.mov")
        let first = AudioTrackInfo(id: 2, number: 1, language: nil, title: nil, codec: "aac", channels: 2, isDefault: true)
        let second = AudioTrackInfo(
            id: 3,
            number: 2,
            language: "eng",
            title: "Commentary: Director",
            codec: "aac",
            channels: 6,
            isDefault: false
        )
        #expect(AudioExport.fileName(video: video, track: first, trackCount: 1, format: .m4a) == "Film.m4a")
        #expect(AudioExport.fileName(video: video, track: first, trackCount: 2, format: .wav) == "Film - Audio 1.wav")
        #expect(AudioExport.fileName(video: video, track: second, trackCount: 2, format: .flac)
            == "Film - Audio 2 (eng, Commentary_ Director).flac")
        #expect(AudioExport.initiallyTicked([first, second]) == [2])
        let neither = [second, AudioTrackInfo(id: 4, number: 2, language: nil, title: nil, codec: "pcm", channels: 1, isDefault: false)]
        #expect(AudioExport.initiallyTicked([neither[1], neither[0]]) == [4])
        #expect(AudioExport.initiallyTicked([]).isEmpty)
    }

    @Test func listsAVideosTracksAndSavesEachWholeInItsOwnChannels() async throws {
        let folder = try TemporaryDirectory()
        let video = try await Self.videoWithTwoTracks(in: folder.url)
        // For the app's `-JGAudioExportCheck`: a copy of the video where `JG_KEEP_VIDEO` says.
        if let keep = ProcessInfo.processInfo.environment["JG_KEEP_VIDEO"] {
            try? FileManager.default.copyItem(at: video, to: URL(fileURLWithPath: keep))
        }
        let tracks = try await AudioExport.tracks(of: video)
        #expect(tracks.map(\.number) == [1, 2])
        #expect(tracks.map(\.channels) == [1, 6])
        #expect(tracks.map(\.codec) == ["pcm", "pcm"])
        #expect(tracks.map(\.language) == ["eng", "fra"])
        let surround = try #require(tracks.last)
        for format in AudioExportFormat.allCases {
            let name = AudioExport.fileName(video: video, track: surround, trackCount: 2, format: format)
            let saved = try await AudioExport.save(video: video, track: surround.id, as: name, into: folder.url)
            let file = try AVAudioFile(forReading: saved)
            #expect(saved.lastPathComponent == name)
            #expect(file.fileFormat.channelCount == 6, "\(format)")
            #expect(abs(Double(file.length) / file.fileFormat.sampleRate - 1) < 0.05, "\(format)")
        }
        let mono = try await AudioExport.save(video: video, track: tracks[0].id, as: "clip.m4a", into: folder.url)
        let again = try await AudioExport.save(video: video, track: tracks[0].id, as: "clip.m4a", into: folder.url)
        #expect(mono.lastPathComponent == "clip.m4a")
        #expect(again.lastPathComponent == "clip 2.m4a")
        #expect(try AVAudioFile(forReading: again).fileFormat.channelCount == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .allSatisfy { !$0.hasPrefix("jGlancer-audio-") })
    }

    /// A one-second movie with a mono track ("eng") and a 5.1 track ("fra"), both PCM.
    static func videoWithTwoTracks(in folder: URL) async throws -> URL {
        let picture = folder.appendingPathComponent("picture.mov")
        try await MediaFactory.mov(at: picture, width: 32, height: 32, frames: 30, fps: 30)
        let mono = folder.appendingPathComponent("mono.wav")
        try tone(at: mono, channels: 1, tag: kAudioChannelLayoutTag_Mono)
        let surround = folder.appendingPathComponent("surround.wav")
        try tone(at: surround, channels: 6, tag: kAudioChannelLayoutTag_MPEG_5_1_A)
        // Sources outlive the use of their tracks, and PCM needs precise timing (D-21).
        let precise = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        let composition = AVMutableComposition(urlAssetInitializationOptions: precise)
        let second = CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1))
        var assets: [AVURLAsset] = []
        for (source, type) in [(picture, AVMediaType.video), (mono, .audio), (surround, .audio)] {
            let asset = AVURLAsset(url: source, options: precise)
            assets.append(asset)
            let track = try #require(try await asset.loadTracks(withMediaType: type).first)
            let added = try #require(composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid))
            try added.insertTimeRange(second, of: track, at: .zero)
            if type == .audio {
                added.languageCode = source == mono ? "eng" : "fra"
            }
        }
        let video = folder.appendingPathComponent("clip.mov")
        let session = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        try await session.export(to: video, as: .mov)
        withExtendedLifetime(assets) {}
        return video
    }

    private static func tone(at url: URL, channels: AVAudioChannelCount, tag: AudioChannelLayoutTag) throws {
        let layout = try #require(AVAudioChannelLayout(layoutTag: tag))
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channelLayout: layout)
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVChannelLayoutKey: Data(
                bytes: layout.layout, count: MemoryLayout<AudioChannelLayout>.size
            ),
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000))
        buffer.frameLength = 48000
        for channel in 0 ..< Int(channels) {
            for frame in 0 ..< 48000 {
                buffer.floatChannelData?[channel][frame] = 0.3 * sin(Float(frame) * Float(channel + 2) * 0.02)
            }
        }
        try file.write(from: buffer)
    }
}

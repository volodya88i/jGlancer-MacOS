import AVFoundation
import Foundation
import JGTestSupport
import Testing
@testable import JGConvert

struct AudioConvertTests {
    @Test func everyAudioFormatIsWrittenWithItsTags() async throws {
        let folder = try TemporaryDirectory()
        let song = try await Self.taggedSong(in: folder.url)
        for format in AudioConvertFormat.allCases {
            var choice = ConvertChoice()
            choice.audioFormat = format
            let out = folder.url.appendingPathComponent(format.rawValue, isDirectory: true)
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let made: URL
            do {
                made = try await MediaConverter.convert(song, kind: .audio, choice: choice, into: out)
            } catch {
                Issue.record("\(format): \(error)")
                continue
            }
            #expect(made.lastPathComponent == "Song.\(format.fileExtension)")
            switch format {
            case .opus:
                let pages = try OggPage.read(made)
                #expect(pages.first?.flags == 0x02)
                #expect(pages.last?.flags == 0x04)
                let checksumsMatch = pages.allSatisfy(\.checksumMatches)
                #expect(checksumsMatch)
                let head = try #require(pages.first).body.prefix(8)
                #expect(head == Data("OpusHead".utf8))
                #expect((String(bytes: pages[1].body, encoding: .utf8) ?? "").contains("TITLE=Test Title"))
                // Two seconds at 48 kHz, plus the encoder's delay.
                let granule = try #require(pages.last?.granule)
                #expect(abs(Double(granule) - 96000) < 2000)
            case .flac:
                let file = try AVAudioFile(forReading: made)
                #expect(abs(Double(file.length) / file.fileFormat.sampleRate - 2) < 0.05)
                let bytes = try Data(contentsOf: made)
                #expect(bytes.range(of: Data("ARTIST=Test Artist".utf8)) != nil)
            case .wav:
                let file = try AVAudioFile(forReading: made)
                #expect(file.fileFormat.channelCount == 2)
                #expect(abs(Double(file.length) / file.fileFormat.sampleRate - 2) < 0.05)
            case .m4a, .alac:
                let asset = AVURLAsset(url: made)
                let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
                let description = try #require(try await track.load(.formatDescriptions).first)
                let id = CMFormatDescriptionGetMediaSubType(description)
                #expect(id == (format == .alac ? kAudioFormatAppleLossless : kAudioFormatMPEG4AAC))
                let titles = try await AVMetadataItem.metadataItems(
                    from: asset.load(.commonMetadata), withKey: AVMetadataKey.commonKeyTitle, keySpace: .common
                )
                #expect(try await titles.first?.load(.stringValue) == "Test Title", "\(format)")
            }
        }
    }

    @Test func aVideoWithoutSoundCannotBecomeSoundOnly() async throws {
        let folder = try TemporaryDirectory()
        let movie = folder.url.appendingPathComponent("silent.mov")
        try await MediaFactory.mov(at: movie, width: 32, height: 32, frames: 10, fps: 30)
        var choice = ConvertChoice()
        choice.videoFormat = .soundOnly
        await #expect(throws: ConvertError.noSound) {
            try await MediaConverter.convert(movie, kind: .video, choice: choice, into: nil)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == ["silent.mov"])
    }

    /// "Song.m4a": two seconds of stereo AAC at 44.1 kHz titled "Test Title" by "Test Artist".
    static func taggedSong(in folder: URL) async throws -> URL {
        let wave = folder.appendingPathComponent("tone.wav")
        try tone(at: wave)
        let song = folder.appendingPathComponent("Song.m4a")
        // The source outlives the export, with precise timing for PCM (D-21).
        let source = AVURLAsset(url: wave, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let session = try #require(AVAssetExportSession(asset: source, presetName: AVAssetExportPresetAppleM4A))
        session.metadata = [Self.item(.commonKeyTitle, "Test Title"), Self.item(.commonKeyArtist, "Test Artist")]
        try await session.export(to: song, as: .m4a)
        withExtendedLifetime(source) {}
        try FileManager.default.removeItem(at: wave)
        return song
    }

    /// Two seconds of 16-bit stereo at 44.1 kHz, closed when this returns.
    private static func tone(at url: URL) throws {
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 88200))
        buffer.frameLength = 88200
        for channel in 0 ..< 2 {
            for frame in 0 ..< 88200 {
                buffer.floatChannelData?[channel][frame] = 0.3 * sin(Float(frame) * 0.06 * Float(channel + 1))
            }
        }
        try file.write(from: buffer)
    }

    private static func item(_ key: AVMetadataKey, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.keySpace = .common
        item.key = key.rawValue as NSString
        item.value = value as NSString
        return item
    }
}

/// An Ogg page as read back: flags, granule, body and whether its CRC is right.
struct OggPage {
    let flags: UInt8
    let granule: Int64
    let body: Data
    let checksumMatches: Bool

    static func read(_ url: URL) throws -> [OggPage] {
        let data = try Data(contentsOf: url)
        var pages: [OggPage] = []
        var offset = 0
        while offset + 27 <= data.count {
            guard data[offset ..< offset + 4] == Data("OggS".utf8) else { throw ConvertError.failed }
            let segments = Int(data[offset + 26])
            let lacing = data[offset + 27 ..< offset + 27 + segments]
            let length = lacing.reduce(0) { $0 + Int($1) }
            let end = offset + 27 + segments + length
            var page = Data(data[offset ..< end])
            let stored = page[22 ..< 26].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            page.replaceSubrange(22 ..< 26, with: Data(count: 4))
            let granule = data[offset + 6 ..< offset + 14].withUnsafeBytes { $0.loadUnaligned(as: Int64.self) }
            pages.append(OggPage(
                flags: data[offset + 5], granule: granule, body: Data(data[offset + 27 + segments ..< end]),
                checksumMatches: OggCRC.checksum(page) == UInt32(littleEndian: stored)
            ))
            offset = end
        }
        return pages
    }
}

import AVFoundation
import Foundation
import JGTestSupport
import Testing
@testable import JGConvert

struct VideoConvertTests {
    @Test func videosBecomeScaledMP4InEitherCodec() async throws {
        let folder = try TemporaryDirectory()
        let movie = folder.url.appendingPathComponent("wide.mov")
        try await MediaFactory.mov(at: movie, width: 640, height: 360, frames: 15, fps: 30)
        for (format, codec) in [(VideoConvertFormat.h264, kCMVideoCodecType_H264), (.hevc, kCMVideoCodecType_HEVC)] {
            var choice = ConvertChoice()
            choice.videoFormat = format
            choice.videoSize = 240
            let made = try await MediaConverter.convert(movie, kind: .video, choice: choice, into: nil)
            let track = try #require(try await AVURLAsset(url: made).loadTracks(withMediaType: .video).first)
            let (size, descriptions) = try await track.load(.naturalSize, .formatDescriptions)
            #expect(size == CGSize(width: 426, height: 240), "\(format)")
            #expect(descriptions.first.map(CMFormatDescriptionGetMediaSubType) == codec, "\(format)")
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.url.path).sorted()
        #expect(left == ["wide 2.mp4", "wide.mov", "wide.mp4"], "\(left)")
    }

    /// Under load AVAssetWriter calls back before it deletes its safe-save copy; the conversion waits for it.
    @Test func conversionsAtOnceLeaveOnlyTheNewFilesWhenTheyReturn() async throws {
        let leftovers = try await withThrowingTaskGroup(of: [String].self) { group in
            for _ in 0 ..< 4 {
                group.addTask {
                    let folder = try TemporaryDirectory()
                    let movie = folder.url.appendingPathComponent("wide.mov")
                    try await MediaFactory.mov(at: movie, width: 640, height: 360, frames: 15, fps: 30)
                    var hidden: [String] = []
                    for format in [VideoConvertFormat.h264, .hevc] {
                        var choice = ConvertChoice()
                        choice.videoFormat = format
                        choice.videoSize = 240
                        _ = try await MediaConverter.convert(movie, kind: .video, choice: choice, into: nil)
                        hidden += try FileManager.default.contentsOfDirectory(atPath: folder.url.path).filter { $0.hasPrefix(".") }
                    }
                    return hidden
                }
            }
            return try await group.reduce(into: []) { $0 += $1 }
        }
        #expect(leftovers.isEmpty, "\(leftovers)")
    }

    @Test func aTurnedVideoComesOutUpright() async throws {
        let folder = try TemporaryDirectory()
        let flat = folder.url.appendingPathComponent("flat.mov")
        try await MediaFactory.mov(at: flat, width: 64, height: 32, frames: 10, fps: 30)
        let turned = folder.url.appendingPathComponent("turned.mov")
        let asset = AVURLAsset(url: flat)
        let composition = AVMutableComposition()
        let source = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let track = try #require(composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try await track.insertTimeRange(source.load(.timeRange), of: source, at: .zero)
        track.preferredTransform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 32, ty: 0)
        let session = try #require(AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough))
        try await session.export(to: turned, as: .mov)
        withExtendedLifetime(asset) {}
        let made = try await MediaConverter.convert(turned, kind: .video, choice: ConvertChoice(), into: nil)
        let out = try #require(try await AVURLAsset(url: made).loadTracks(withMediaType: .video).first)
        let (size, transform) = try await out.load(.naturalSize, .preferredTransform)
        #expect(size == CGSize(width: 32, height: 64))
        #expect(transform == .identity)
    }

    @Test func aStoppedConversionLeavesNothing() async throws {
        let folder = try TemporaryDirectory()
        let movie = folder.url.appendingPathComponent("long.mov")
        try await MediaFactory.mov(at: movie, width: 640, height: 360, frames: 240, fps: 30)
        let task = Task { try await MediaConverter.convert(movie, kind: .video, choice: ConvertChoice(), into: nil) }
        try await Task.sleep(for: .milliseconds(30))
        task.cancel()
        let result = await task.result
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.url.path)
        if case .failure = result {
            #expect(left == ["long.mov"], "\(left)")
        } else {
            #expect(left.sorted() == ["long.mov", "long.mp4"])
        }
    }
}

import CoreGraphics
import Foundation
import JGTestSupport
import Testing
@testable import JGConvert

struct ConvertNamingTests {
    @Test func namesNeverTakeAnExistingFileTheOriginalIncluded() throws {
        let folder = try TemporaryDirectory()
        let photo = try folder.write("IMG_1.jpg")
        var choice = ConvertChoice()
        #expect(ConvertNaming.target(for: photo, kind: .photo, choice: choice, folder: nil).lastPathComponent == "IMG_1 2.jpg")
        choice.photoFormat = .heic
        #expect(ConvertNaming.target(for: photo, kind: .photo, choice: choice, folder: nil).lastPathComponent == "IMG_1.heic")
        let elsewhere = folder.url.appendingPathComponent("out", isDirectory: true)
        #expect(ConvertNaming.target(for: photo, kind: .photo, choice: choice, folder: elsewhere).deletingLastPathComponent() == elsewhere)
        let target = folder.url.appendingPathComponent("IMG_1.heic")
        #expect(ConvertNaming.partial(for: target).lastPathComponent == ".IMG_1.partial.heic")
    }

    @Test func extensionsFollowTheKindAndFormat() {
        var choice = ConvertChoice()
        #expect(choice.fileExtension(for: .video) == "mp4")
        choice.videoFormat = .soundOnly
        choice.audioFormat = .opus
        #expect(choice.fileExtension(for: .video) == "opus")
        choice.audioFormat = .alac
        #expect(choice.fileExtension(for: .audio) == "m4a")
        choice.photoFormat = .tiff
        #expect(choice.fileExtension(for: .photo) == "tif")
    }

    @Test func choicesSurviveMissingAndUnknownValues() throws {
        let json = #"{"photoFormat":"webp","videoSize":720,"audioFormat":"flac"}"#
        let choice = try JSONDecoder().decode(ConvertChoice.self, from: Data(json.utf8))
        #expect(choice.photoFormat == .jpeg)
        #expect(choice.videoSize == 720)
        #expect(choice.audioFormat == .flac)
        #expect(choice.photoQuality == .high)
    }

    @Test func videoSizesAreEvenAndNeverEnlarged() {
        #expect(ConvertSettings.videoSize(CGSize(width: 1920, height: 1080), shorterSide: 720) == CGSize(width: 1280, height: 720))
        #expect(ConvertSettings.videoSize(CGSize(width: 640, height: 360), shorterSide: 240) == CGSize(width: 426, height: 240))
        #expect(ConvertSettings.videoSize(CGSize(width: 1080, height: 1920), shorterSide: 2160) == CGSize(width: 1080, height: 1920))
        #expect(ConvertSettings.videoSize(CGSize(width: 641, height: 361), shorterSide: nil) == CGSize(width: 642, height: 362))
    }

    @Test func bitRatesFollowQualityCodecAndSource() {
        let fullHD = CGSize(width: 1920, height: 1080)
        let high = ConvertSettings.videoBitRate(size: fullHD, framesPerSecond: 30, format: .h264, quality: .high, sourceBitRate: 0)
        #expect(high == 6_220_800)
        let hevc = ConvertSettings.videoBitRate(size: fullHD, framesPerSecond: 30, format: .hevc, quality: .high, sourceBitRate: 0)
        #expect(hevc == 3_732_480)
        #expect(ConvertSettings.videoBitRate(size: fullHD, framesPerSecond: 30, format: .h264, quality: .high, sourceBitRate: 2_000_000)
            == 2_000_000)
        #expect(ConvertSettings.videoBitRate(
            size: CGSize(width: 64, height: 64),
            framesPerSecond: 0,
            format: .h264,
            quality: .small,
            sourceBitRate: 0
        )
            == 200_000)
        #expect(ConvertSettings.aacBitRate(256_000, sampleRate: 44100, channels: 2) == 256_000)
        #expect(ConvertSettings.aacBitRate(256_000, sampleRate: 8000, channels: 1) == 24000)
    }
}

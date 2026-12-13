import CoreGraphics
import Foundation
import ImageIO
import JGTestSupport
import Testing
@testable import JGConvert

struct PhotoConvertTests {
    @Test func aTurnedPhotoComesOutUprightWithItsDetailsAndLocationUnlessRemoved() async throws {
        let folder = try TemporaryDirectory()
        let source = folder.url.appendingPathComponent("turned.jpg")
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 48.1, kCGImagePropertyGPSLatitudeRef: "N"]
        let tiff: [CFString: Any] = [kCGImagePropertyTIFFMake: "Maker", kCGImagePropertyTIFFModel: "Model 1"]
        try MediaFactory.jpeg(
            at: source, width: 300, height: 200, orientation: 6, captured: "2024:05:01 10:00:00",
            extra: [kCGImagePropertyGPSDictionary: gps, kCGImagePropertyTIFFDictionary: tiff]
        )
        var choice = ConvertChoice()
        choice.photoFormat = .heic
        let made = try await MediaConverter.convert(source, kind: .photo, choice: choice, into: nil)
        let properties = try Self.properties(made)
        #expect(made.lastPathComponent == "turned.heic")
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 200)
        #expect(properties[kCGImagePropertyPixelHeight] as? Int == 300)
        #expect((properties[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == "2024:05:01 10:00:00")
        #expect((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String == "Model 1")
        #expect(properties[kCGImagePropertyGPSDictionary] != nil)
        choice.photoFormat = .jpeg
        choice.removesLocation = true
        let hidden = try await MediaConverter.convert(source, kind: .photo, choice: choice, into: nil)
        #expect(hidden.lastPathComponent == "turned 2.jpg")
        #expect(try Self.properties(hidden)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test func everyFormatIsWrittenAndSizesAreNeverEnlarged() async throws {
        let folder = try TemporaryDirectory()
        let source = folder.url.appendingPathComponent("wide.jpg")
        try MediaFactory.jpeg(at: source, width: 400, height: 100)
        let out = folder.url.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let types: [PhotoConvertFormat: String] = [
            .jpeg: "public.jpeg", .heic: "public.heic", .avif: "public.avif", .png: "public.png", .tiff: "public.tiff",
        ]
        for format in PhotoConvertFormat.allCases {
            var choice = ConvertChoice()
            choice.photoFormat = format
            choice.photoSize = format == .png ? 200 : 3840
            let made = try await MediaConverter.convert(source, kind: .photo, choice: choice, into: out)
            let image = try #require(CGImageSourceCreateWithURL(made as CFURL, nil))
            #expect(CGImageSourceGetType(image) as String? == types[format], "\(format)")
            #expect(try Self.properties(made)[kCGImagePropertyPixelWidth] as? Int == (format == .png ? 200 : 400), "\(format)")
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: out.path)
        #expect(left.count == 5)
        #expect(!left.contains { $0.contains("partial") })
    }

    @Test func transparencyLiesOnWhiteInJPEG() async throws {
        let folder = try TemporaryDirectory()
        let source = folder.url.appendingPathComponent("clear.png")
        let context = try #require(CGContext(
            data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.clear(CGRect(x: 0, y: 0, width: 20, height: 20))
        let destination = try #require(CGImageDestinationCreateWithURL(source as CFURL, "public.png" as CFString, 1, nil))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        let made = try await MediaConverter.convert(source, kind: .photo, choice: ConvertChoice(), into: nil)
        let image = try #require(CGImageSourceCreateWithURL(made as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let pixel = try #require(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        pixel.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let red = try #require(pixel.data).assumingMemoryBound(to: UInt8.self)[0]
        #expect(red > 245)
    }

    static func properties(_ url: URL) throws -> [CFString: Any] {
        let image = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any])
    }
}

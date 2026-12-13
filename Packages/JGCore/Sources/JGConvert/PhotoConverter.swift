import CoreGraphics
import Foundation
import ImageIO

/// Photos through ImageIO: decoded upright (rotation applied, HEIC and RAW included), scaled with ImageIO's
/// high-quality filter at decode time (never enlarged), written in the chosen format. JPEG, HEIC and TIFF (LZW) keep
/// the date taken, the camera and (unless removed) the location; PNG and AVIF carry no camera details. JPEG has no
/// transparency: it lies on white. Colour profiles stay as they are (macOS manages colour).
enum PhotoConverter {
    static func convert(_ source: URL, to url: URL, choice: ConvertChoice) throws {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let image = CGImageSourceCreateWithURL(source as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw ConvertError.unreadable }
        let longest = max(width, height)
        let decoding: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(choice.photoSize ?? longest, longest),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard var picture = CGImageSourceCreateThumbnailAtIndex(image, 0, decoding as CFDictionary) else {
            throw ConvertError.unreadable
        }
        let format = choice.photoFormat
        if format == .jpeg, hasAlpha(picture) {
            picture = try onWhite(picture)
        }
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, format.typeIdentifier as CFString, 1, nil) else {
            throw ConvertError.unsupported
        }
        var written: [CFString: Any] = [kCGImagePropertyOrientation: 1]
        if format.hasQuality {
            written[kCGImageDestinationLossyCompressionQuality] = ConvertSettings.photoQuality(choice.photoQuality, format)
        }
        if format.keepsCameraDetails {
            written.merge(cameraDetails(properties, picture, removesLocation: choice.removesLocation)) { $1 }
        }
        if format == .tiff {
            var tiff = written[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            tiff[kCGImagePropertyTIFFCompression] = 5 // LZW
            written[kCGImagePropertyTIFFDictionary] = tiff
        }
        CGImageDestinationAddImage(destination, picture, written as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ConvertError.failed }
    }

    /// Exif (with the new size), GPS unless removed, and the TIFF block's camera, software, date, artist and
    /// copyright; never the orientation (the pixels are upright).
    private static func cameraDetails(
        _ properties: [CFString: Any], _ picture: CGImage, removesLocation: Bool
    ) -> [CFString: Any] {
        var details: [CFString: Any] = [:]
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = picture.width
            exif[kCGImagePropertyExifPixelYDimension] = picture.height
            details[kCGImagePropertyExifDictionary] = exif
        }
        if !removesLocation, let gps = properties[kCGImagePropertyGPSDictionary] {
            details[kCGImagePropertyGPSDictionary] = gps
        }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            let kept: [CFString] = [
                kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFSoftware,
                kCGImagePropertyTIFFDateTime, kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright,
            ]
            details[kCGImagePropertyTIFFDictionary] = tiff.filter { kept.contains($0.key) }
        }
        return details
    }

    private static func hasAlpha(_ picture: CGImage) -> Bool {
        ![.none, .noneSkipFirst, .noneSkipLast].contains(picture.alphaInfo)
    }

    /// The picture laid on white, in its own RGB colour space (else sRGB).
    private static func onWhite(_ picture: CGImage) throws -> CGImage {
        let space = picture.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space, let context = CGContext(
            data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw ConvertError.failed }
        let rect = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.draw(picture, in: rect)
        guard let flat = context.makeImage() else { throw ConvertError.failed }
        return flat
    }
}

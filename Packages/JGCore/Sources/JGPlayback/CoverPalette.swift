import CoreGraphics
import Foundation

/// A color as red, green and blue in 0 … 1 (sRGB).
public struct PaletteColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// `self` moved `amount` (0 … 1) of the way to `other`.
    public func mixed(with other: PaletteColor, _ amount: Double) -> PaletteColor {
        PaletteColor(
            red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount
        )
    }

    public static let white = PaletteColor(red: 1, green: 1, blue: 1)
    public static let black = PaletteColor(red: 0, green: 0, blue: 0)
}

/// Three colors of a cover for the live backdrop (MAC-074, Windows WIN-119): the cover at 16 × 16; each pixel's
/// vividness = saturation × value; pixels above 0.12 go into 24 hue bins weighted by vividness; the heaviest bins at
/// least 40° apart give up to three colors (the weighted average of their pixels). Missing ones are the first mixed
/// 35 % toward white, then 45 % toward black; a grey cover gives its average and those.
public enum CoverPalette {
    static let side = 16
    static let bins = 24
    static let vividEnough = 0.12
    static let hueGap = 40.0

    public static func colors(of image: CGImage) -> [PaletteColor] {
        let pixels = sample(image)
        guard !pixels.isEmpty else { return [] }
        var weights = [Double](repeating: 0, count: bins)
        var sums = [PaletteColor](repeating: .black, count: bins)
        for pixel in pixels {
            let (hue, vividness) = hueAndVividness(pixel)
            guard vividness > vividEnough else { continue }
            let bin = min(Int(hue / (360.0 / Double(bins))), bins - 1)
            weights[bin] += vividness
            sums[bin].red += pixel.red * vividness
            sums[bin].green += pixel.green * vividness
            sums[bin].blue += pixel.blue * vividness
        }
        var chosen: [Int] = []
        for bin in weights.indices.sorted(by: { weights[$0] > weights[$1] }) where weights[bin] > 0 && chosen.count < 3 {
            let center = (Double(bin) + 0.5) * 360 / Double(bins)
            let farEnough = chosen.allSatisfy { other in
                let distance = abs(center - (Double(other) + 0.5) * 360 / Double(bins))
                return min(distance, 360 - distance) >= hueGap
            }
            if farEnough {
                chosen.append(bin)
            }
        }
        var colors = chosen.map { bin in
            PaletteColor(red: sums[bin].red / weights[bin], green: sums[bin].green / weights[bin], blue: sums[bin].blue / weights[bin])
        }
        if colors.isEmpty {
            let count = Double(pixels.count)
            colors = [PaletteColor(
                red: pixels.map(\.red).reduce(0, +) / count, green: pixels.map(\.green).reduce(0, +) / count,
                blue: pixels.map(\.blue).reduce(0, +) / count
            )]
        }
        let first = colors[0]
        if colors.count < 2 {
            colors.append(first.mixed(with: .white, 0.35))
        }
        if colors.count < 3 {
            colors.append(first.mixed(with: .black, 0.45))
        }
        return colors
    }

    private static func sample(_ image: CGImage) -> [PaletteColor] {
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        return stride(from: 0, to: bytes.count, by: 4).compactMap { offset in
            let alpha = Double(bytes[offset + 3]) / 255
            guard alpha > 0 else { return nil }
            return PaletteColor(
                red: Double(bytes[offset]) / 255 / alpha, green: Double(bytes[offset + 1]) / 255 / alpha,
                blue: Double(bytes[offset + 2]) / 255 / alpha
            )
        }
    }

    /// Hue in degrees and saturation × value.
    static func hueAndVividness(_ color: PaletteColor) -> (Double, Double) {
        let high = max(color.red, color.green, color.blue)
        let low = min(color.red, color.green, color.blue)
        let range = high - low
        guard high > 0, range > 0 else { return (0, 0) }
        var hue = if high == color.red {
            60 * ((color.green - color.blue) / range)
        } else if high == color.green {
            60 * ((color.blue - color.red) / range + 2)
        } else {
            60 * ((color.red - color.green) / range + 4)
        }
        if hue < 0 {
            hue += 360
        }
        // Saturation (range / high) times value (high).
        return (hue, range)
    }
}

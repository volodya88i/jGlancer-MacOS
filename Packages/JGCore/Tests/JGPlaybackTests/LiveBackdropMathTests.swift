import CoreGraphics
import Foundation
import Testing
@testable import JGPlayback

/// The live backdrop's colors and bass (MAC-074).
struct LiveBackdropMathTests {
    /// A 16 × 16 picture: `split` of it one color, the rest another.
    private func image(_ first: [UInt8], _ second: [UInt8], split: Int = 10) throws -> CGImage {
        var bytes: [UInt8] = []
        for index in 0 ..< 256 {
            let color = index % 16 < split ? first : second
            bytes += color + [255]
        }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(CGImage(
            width: 16, height: 16, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 64,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent
        ))
    }

    @Test func vividHuesComeFirstAndMissingOnesAreMixed() throws {
        let colors = try CoverPalette.colors(of: image([230, 30, 30], [20, 40, 220]))
        #expect(colors.count == 3)
        #expect(colors[0].red > 0.8 && colors[0].blue < 0.2)
        #expect(colors[1].blue > 0.8 && colors[1].red < 0.2)
        // The third: the first toward black.
        #expect(abs(colors[2].red - colors[0].red * 0.55) < 0.01)
    }

    @Test func aGreyCoverGivesItsAverage() throws {
        let colors = try CoverPalette.colors(of: image([120, 120, 120], [120, 120, 120]))
        #expect(colors.count == 3)
        #expect(abs(colors[0].red - 120.0 / 255) < 0.01)
        #expect(colors[1].red > colors[0].red && colors[2].red < colors[0].red)
    }

    private func tone(_ hertz: Double, seconds: Double = 4, rate: Double = 8000, pulse: Bool = false) -> [Float] {
        (0 ..< Int(seconds * rate)).map { index in
            let time = Double(index) / rate
            let gate = pulse ? (time.truncatingRemainder(dividingBy: 0.5) < 0.1 ? 1.0 : 0.05) : 1.0
            return Float(0.5 * gate * sin(2 * Double.pi * hertz * time))
        }
    }

    @Test func bassReadsHighOnlyForBass() {
        let bass = BassEnvelope.make(samples: tone(60), sampleRate: 8000)
        #expect(bass.level.count == 200)
        #expect(bass.value(at: 2).level > 0.8)
        let treble = BassEnvelope.make(samples: tone(440), sampleRate: 8000)
        #expect(treble.value(at: 2).level < 0.3)
        let silence = BassEnvelope.make(samples: [Float](repeating: 0, count: 8000), sampleRate: 8000)
        #expect(silence.level.allSatisfy { $0 == 0 })
    }

    @Test func punchMarksBeats() {
        let beats = BassEnvelope.make(samples: tone(60, pulse: true), sampleRate: 8000)
        let onBeat = beats.value(at: 2.04).punch
        let between = beats.value(at: 2.4).punch
        #expect(onBeat > 0.5)
        #expect(between < onBeat)
    }

    @Test func valuesBetweenStepsAreInterpolated() {
        let envelope = BassEnvelope(level: [0, 1], punch: [1, 0])
        #expect(envelope.value(at: 0.01) == (0.5, 0.5))
        #expect(envelope.value(at: -1) == (0, 0))
        #expect(envelope.value(at: 10) == (0, 0))
    }
}

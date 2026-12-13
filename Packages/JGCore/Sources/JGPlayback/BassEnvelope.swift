import Foundation

/// How strong a song's bass (below 200 Hz) is through it, for the live backdrop (MAC-074, Windows WIN-119, WIN-120):
/// 50 values a second of the level and of its "punch" (the level above its recent average), each 0 … 1.
public struct BassEnvelope: Equatable, Sendable {
    /// Values per second.
    public static let rate = 50.0
    public let level: [Float]
    public let punch: [Float]

    public init(level: [Float], punch: [Float]) {
        self.level = level
        self.punch = punch
    }

    /// Two 200 Hz low-passes, RMS over 40 ms every 20 ms, scaled so the song's 95th percentile is 1; the lows reach 1
    /// only at 30 % or more of the whole sound's RMS, so a song without bass stays low. Punch: the RMS above its average
    /// (0.35 s), scaled by its own 95th percentile (at least 5 % of the level's).
    public static func make(samples: [Float], sampleRate: Double) -> BassEnvelope {
        let hop = max(Int(sampleRate / rate), 1)
        let window = hop * 2
        let lows = lowPass(lowPass(samples, sampleRate: sampleRate), sampleRate: sampleRate)
        var lowRMS: [Double] = []
        var fullRMS: [Double] = []
        var end = hop
        while end <= samples.count {
            let start = max(end - window, 0)
            lowRMS.append(rms(lows, start ..< end))
            fullRMS.append(rms(samples, start ..< end))
            end += hop
        }
        let lowReference = percentile95(lowRMS)
        guard lowReference >= 0.001 else {
            return BassEnvelope(level: [Float](repeating: 0, count: lowRMS.count), punch: [Float](repeating: 0, count: lowRMS.count))
        }
        let scale = max(lowReference, 0.3 * percentile95(fullRMS))
        let smoothing = 1 - exp(-1 / rate / 0.35)
        var average = lowRMS.first ?? 0
        var rises: [Double] = []
        for value in lowRMS {
            rises.append(max(value - average, 0))
            average += (value - average) * smoothing
        }
        let punchScale = max(percentile95(rises), 0.05 * scale)
        return BassEnvelope(
            level: lowRMS.map { Float(min($0 / scale, 1)) },
            punch: rises.map { Float(min($0 / punchScale, 1)) }
        )
    }

    /// Level and punch at `seconds`, linear between values; zero outside the song.
    public func value(at seconds: Double) -> (level: Double, punch: Double) {
        let position = seconds * Self.rate
        guard position >= 0, !level.isEmpty else { return (0, 0) }
        let index = Int(position)
        guard index + 1 < level.count else { return index < level.count ? (Double(level[index]), Double(punch[index])) : (0, 0) }
        let fraction = Float(position - Double(index))
        return (
            Double(level[index] + (level[index + 1] - level[index]) * fraction),
            Double(punch[index] + (punch[index + 1] - punch[index]) * fraction)
        )
    }

    /// The envelope of the song at `url`, decoded at 8 kHz mono as for its key and tempo; nil without audio.
    public static func read(_ url: URL) async -> BassEnvelope? {
        guard let samples = try? await AudioAnalyzer.samples(of: url), !Task.isCancelled else { return nil }
        return make(samples: samples, sampleRate: AudioAnalyzer.sampleRate)
    }

    /// An RBJ Butterworth low-pass at 200 Hz.
    static func lowPass(_ input: [Float], sampleRate: Double) -> [Float] {
        let omega = 2 * Double.pi * 200 / sampleRate
        let alpha = sin(omega) / (2 * 0.5.squareRoot())
        let cosine = cos(omega)
        let norm = 1 + alpha
        let outer = (1 - cosine) / 2 / norm
        let middle = (1 - cosine) / norm
        let back1 = -2 * cosine / norm
        let back2 = (1 - alpha) / norm
        var inputs = (last: 0.0, before: 0.0)
        var outputs = (last: 0.0, before: 0.0)
        return input.map { sample in
            let value = Double(sample)
            let result = outer * value + middle * inputs.last + outer * inputs.before - back1 * outputs.last - back2 * outputs.before
            inputs = (value, inputs.last)
            outputs = (result, outputs.last)
            return Float(result)
        }
    }

    private static func rms(_ values: [Float], _ range: Range<Int>) -> Double {
        guard !range.isEmpty else { return 0 }
        var sum = 0.0
        for index in range {
            sum += Double(values[index]) * Double(values[index])
        }
        return (sum / Double(range.count)).squareRoot()
    }

    private static func percentile95(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        return sorted[min(Int(Double(sorted.count - 1) * 0.95), sorted.count - 1)]
    }
}

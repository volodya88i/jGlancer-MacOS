import AppKit
import JGDesign
import JGPlayback

/// What the live backdrop draws from (MAC-074, Windows WIN-119, WIN-127, WIN-134): three colors of the cover (blended
/// to new ones over 1.2 s), the song's bass at the playhead (eased in over 2 s once read, then followed with 0.06 s up
/// and 0.45 s down), and the waves' own time, which runs faster with the bass while the song plays.
@MainActor
final class LiveBackdropModel {
    private var from: [SIMD3<Float>] = []
    private var target: [SIMD3<Float>] = []
    private var colorsChanged: CFTimeInterval = 0
    /// The cover's colors; nil: the app's (accent and grey).
    private(set) var coverColors: [PaletteColor]?
    private var envelope: BassEnvelope?
    private var envelopeArrived: CFTimeInterval = 0
    private var bass = 0.0
    private var punch = 0.0
    private var time = 0.0
    private var lastStep: CFTimeInterval?

    static let colorBlend = 1.2
    /// Asks the view for a frame when it holds still (paused) and something it shows changed.
    var needsFrame: (@MainActor () -> Void)?
    /// The bass and punch now, for the check.
    var shownBass: (level: Double, punch: Double) {
        (bass, punch)
    }

    var hasEnvelope: Bool {
        envelope != nil
    }

    static let bassFadeIn = 2.0

    /// New cover colors; nil for a song without a cover.
    func setColors(_ colors: [PaletteColor]?) {
        coverColors = colors
        target = []
        needsFrame?()
    }

    func setEnvelope(_ envelope: BassEnvelope?) {
        self.envelope = envelope
        envelopeArrived = CACurrentMediaTime()
    }

    /// One frame's values in `theme`'s colors (the app's, when the cover gave none).
    func uniforms(
        now: CFTimeInterval, size: CGSize, playback: PlaybackController?, isRunning: Bool, theme: BackdropTheme
    ) -> LiveBackdropShader.Uniforms {
        let wanted = coverColors.map { $0.map(Self.linear) } ?? theme.palette
        if target != wanted {
            from = target.isEmpty || !isRunning ? wanted : colors(at: now)
            target = wanted
            colorsChanged = now
        }
        let shown = colors(at: now)
        let seconds = lastStep.map { min(now - $0, 0.25) } ?? 0
        lastStep = now
        if isRunning, let playback {
            let gain = envelope == nil ? 0 : Self.ease(min((now - envelopeArrived) / Self.bassFadeIn, 1))
            let value = envelope?.value(at: playback.mediaSeconds) ?? (level: 0, punch: 0)
            bass = follow(bass, toward: value.level * gain, seconds: seconds)
            punch = follow(punch, toward: value.punch * gain, seconds: seconds)
            time += seconds * (0.05 + 0.22 * bass)
        }
        return LiveBackdropShader.Uniforms(
            size: SIMD2(Float(size.width), Float(size.height)), time: Float(time), bass: Float(bass), punch: Float(punch),
            isDark: theme.isDark ? 1 : 0, color0: SIMD4(shown[0], 1), color1: SIMD4(shown[1], 1), color2: SIMD4(shown[2], 1),
            base: SIMD4(theme.base, 1)
        )
    }

    private func colors(at now: CFTimeInterval) -> [SIMD3<Float>] {
        guard from.count == 3, target.count == 3 else { return target.count == 3 ? target : Array(repeating: .zero, count: 3) }
        let amount = Float(Self.ease(min((now - colorsChanged) / Self.colorBlend, 1)))
        return zip(from, target).map { $0 + ($1 - $0) * amount }
    }

    private func follow(_ value: Double, toward goal: Double, seconds: Double) -> Double {
        let constant = goal > value ? 0.06 : 0.45
        return value + (goal - value) * (1 - exp(-seconds / constant))
    }

    /// The motion curve's ease, cubic-bezier(0.2, 0.7, 0.2, 1), close enough for blends.
    private static func ease(_ progress: Double) -> Double {
        1 - pow(1 - progress, 3)
    }

    static func linear(_ color: PaletteColor) -> SIMD3<Float> {
        SIMD3(linear(color.red), linear(color.green), linear(color.blue))
    }

    static func linear(_ channel: Double) -> Float {
        Float(channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4))
    }

    /// A token's color in an appearance, in linear light.
    static func linear(_ token: JGColorToken, in appearance: NSAppearance) -> SIMD3<Float> {
        var result = SIMD3<Float>(0, 0, 0)
        appearance.performAsCurrentDrawingAppearance {
            if let color = token.nsColor.usingColorSpace(.sRGB) {
                result = SIMD3(linear(color.redComponent), linear(color.greenComponent), linear(color.blueComponent))
            }
        }
        return result
    }
}

/// The theme's part of the backdrop, in linear light: dark or light, the colors without a cover (accent, grey, and
/// the two mixed, WIN-134), and the base it never goes past.
struct BackdropTheme {
    let isDark: Bool
    let palette: [SIMD3<Float>]
    let base: SIMD3<Float>
}

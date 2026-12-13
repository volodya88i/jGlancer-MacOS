import CoreGraphics

/// The song's text in the audio player (MAC-073, Windows WIN-108).
public extension JGMetrics {
    /// The text column: at most this wide, starting at this share of the player's width.
    static let lyricsColumnMaxWidth: CGFloat = 600
    static let lyricsColumnStart: CGFloat = 0.45
    /// Below this width the cover fades out and the column is centred.
    static let lyricsWideWidth: CGFloat = 940
    /// The cover beside the text: moved left by this share of the width, scaled to this.
    static let lyricsCoverShift: CGFloat = 0.22
    static let lyricsCoverScale: CGFloat = 0.88
    /// The column slides in from this far right.
    static let lyricsSlide: CGFloat = 48
    /// Switching the text on or off.
    static let lyricsModeDuration: Double = 0.55
    /// Between lines; extra spacing inside a wrapped line (36 pt line height at 28 pt).
    static let lyricsLineGap: CGFloat = 16
    static let lyricsLineSpacing: CGFloat = 4
    /// The line sung sits with its middle at this share of the column's height.
    static let lyricsAnchor: CGFloat = 0.36
    /// Top and bottom of the column fade out over this height.
    static let lyricsEdgeFade: CGFloat = 84
    /// Lines not sung: dimmer and smaller; more than `lyricsNearLines` away they fade 12 % more per line, to 45 %.
    static let lyricsDimOpacity: Double = 0.28
    static let lyricsDimScale: CGFloat = 0.94
    static let lyricsNearLines = 3
    static let lyricsFarFadeStep: Double = 0.12
    static let lyricsFarFadeFloor: Double = 0.45
    /// Text without timing.
    static let lyricsUnsyncedOpacity: Double = 0.78
    /// The line sung with timed words: words not sung yet.
    static let lyricsUnsungWordOpacity: Double = 0.42
    /// A line under the pointer (synced text: a click plays from it).
    static let lyricsHoverOpacity: Double = 0.62
    static let lyricsHoverWashOpacity: Double = 0.06
    /// A line sung brightens (and the others dim) easing toward it with this time constant (seconds), as on Windows.
    static let lyricsEmphasisEase: Double = 0.16
    /// Lines move to the line sung in a wave: each starts this much after the one before, at most 12 steps, and
    /// glides on its own critically damped spring of `lyricsSpringRate` per second (Windows `LyricsSpringRate`), so
    /// the text stretches and settles like jelly and keeps its speed when the line changes mid-move.
    static let lyricsWaveStep: Double = 0.045
    static let lyricsSpringRate: Double = 11
    /// After the wheel, synced text returns to the line sung this much later.
    static let lyricsWheelReturn: Double = 3
    /// A pause of three seconds or more: three dots this big, this far apart, breathing ±14 % every 1.8 s.
    static let lyricsDotSide: CGFloat = 9
    static let lyricsDotBreath: Double = 0.14
    static let lyricsDotPeriod: Double = 1.8
    /// "Looking for the text…" only after this long.
    static let lyricsLookingDelay: Double = 0.35
    /// With the text shown (Windows W-145): the cover and the text grow with the window, z = the stage area's height
    /// over the first or the window's width over the second, whichever is less, held to 1 … `lyricsZoomMax`; in
    /// perspective that is their size halfway across.
    static let lyricsZoomHeight: Double = 600
    static let lyricsZoomWidth: Double = 860
    static let lyricsZoomMax: Double = 3
    /// The text's own width is never below this in perspective (the text gets smaller instead).
    static let lyricsColumnMinWidth: Double = 320
    /// Room left of the lines for the wash under a hovered one (the messages start there too).
    static let lyricsInset: CGFloat = JGSpacing.s
    /// A new text's lines rise this far into place, one after another (seconds per line), over `lyricsAppearDuration`.
    static let lyricsAppearRise: CGFloat = 14
    static let lyricsAppearStagger: Double = 0.035
    static let lyricsAppearDuration: Double = 0.5
    /// In perspective (Windows W-145): the cover and the text turn this far about their edge nearer the window's middle
    /// (radians, 32°); the text's outer edge looks this many times as tall as its turning edge; the cover is this share
    /// of its flat size beside the text.
    static let perspectiveAngle: Double = 0.56
    static let perspectiveRatio: Double = 1.8
    static let perspectiveCoverShare: Double = 0.85
}

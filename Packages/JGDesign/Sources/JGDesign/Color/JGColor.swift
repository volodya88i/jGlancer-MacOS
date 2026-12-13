/// The color palette (docs/DESIGN.md §3). The only place in the project where hex values live.
///
/// Cool near-black and paper-white neutrals with one blue accent and an orange `live` color for what plays now
/// (0.7.0, Windows W-138, D-135). Every pair the design uses is checked for WCAG contrast by `ContrastTests`.
public enum JGColor {
    /// Window background.
    public static let bgBase = JGColorToken("bg.base", dark: 0x050608, light: 0xF3F4F7, black: 0x000000)
    /// Sidebar, panes, bars, panels.
    public static let bgPanel = JGColorToken("bg.panel", dark: 0x0A0B0E, light: 0xFFFFFF, black: 0x000000)
    /// Hover, selected rows, menus, floating panels, segmented-control tracks.
    public static let bgRaised = JGColorToken("bg.raised", dark: 0x16181F, light: 0xE6E8EE, black: 0x17181D)
    /// Behind photos and video in the viewer.
    public static let bgMedia = JGColorToken("bg.media", dark: 0x020203, light: 0xE8EAEF, black: 0x000000)
    /// The window's mini player: as `bg.raised`, black in the Black theme (W-97).
    public static let bgPopup = JGColorToken("bg.popup", dark: 0x111318, light: 0xFFFFFF, black: 0x0B0C0F)

    /// 1-pixel dividers. Quiet at normal contrast; ≥ 3:1 with Increase Contrast.
    public static let lineHair = JGColorToken(
        "line.hair", dark: 0x1C1E24, light: 0xE0E3E9,
        darkIncreasedContrast: 0x6F7586, lightIncreasedContrast: 0x7C8292, black: 0x16171B
    )
    /// Outlines of secondary buttons and fields, hover borders. ≥ 3:1 with Increase Contrast.
    public static let lineStrong = JGColorToken(
        "line.strong", dark: 0x2D3038, light: 0xC8CCD5,
        darkIncreasedContrast: 0x8A90A1, lightIncreasedContrast: 0x5E6474, black: 0x30333A
    )

    /// Titles, names, key labels.
    public static let textPrimary = JGColorToken("text.primary", dark: 0xF3F4F7, light: 0x0B0D12)
    /// Body text and captions.
    public static let textSecondary = JGColorToken("text.secondary", dark: 0x9298A8, light: 0x4A5061)
    /// Section labels, hints. Becomes `text.secondary` with Increase Contrast.
    public static let textTertiary = JGColorToken(
        "text.tertiary", dark: 0x7D8395, light: 0x585E70,
        darkIncreasedContrast: 0x9298A8, lightIncreasedContrast: 0x4A5061
    )

    /// The single accent: selection edges, progress, switches. Never a large fill. Blue by default since 0.7.0
    /// (D-135; lavender stays among the choices), the same in every theme (D-105); a chosen color is exact in every
    /// theme.
    public static let accent = JGColorToken("accent", dark: 0x2F5BFF, light: 0x2F5BFF)
    /// The accent for text and thin glyphs: a chosen color moves only in lightness, so it reads on each theme's surfaces.
    public static let accentText = JGColorToken("accent.text", dark: 0x496FFF, light: 0x2F5BFF, black: 0x3E67FF)
    /// What sits on an accent fill: a switch's knob, a tick, the chosen segment's word.
    public static let accentOn = JGColorToken("accent.on", dark: 0xFFFFFF, light: 0xFFFFFF)
    /// Selection fill.
    public static let accentDim = JGColorToken("accent.dim", dark: 0x1F2A51, light: 0xDBE2FA)

    /// Destructive actions.
    public static let danger = JGColorToken("danger", dark: 0xFF6B6B, light: 0xC23737)
    /// Confirmations.
    public static let success = JGColorToken("success", dark: 0x4FD19A, light: 0x177851)
    /// Cautions.
    public static let warning = JGColorToken("warning", dark: 0xF0B04A, light: 0x866207)
    /// What plays now, and only that: the playhead, the playing row's mark (0.7.0, W-138).
    public static let live = JGColorToken("live", dark: 0xFF5C33, light: 0xD9441C, black: 0xFF5C33)

    /// Flag stars (DECISIONS D-57), on a tile's badge (`bg.base` at `JGMetrics.flagBadgeOpacity`) or beside a name;
    /// ≥ 3:1 over any media.
    public static let flagRed = JGColorToken("flag.red", dark: 0xFF8080, light: 0x9E1C12)
    public static let flagOrange = JGColorToken("flag.orange", dark: 0xFF9F43, light: 0x8A3C00)
    public static let flagYellow = JGColorToken("flag.yellow", dark: 0xF5D547, light: 0x664C00)
    public static let flagGreen = JGColorToken("flag.green", dark: 0x4FD19A, light: 0x0F5E3A)
    public static let flagBlue = JGColorToken("flag.blue", dark: 0x6BB3FF, light: 0x1A4FA3)
    public static let flagPurple = JGColorToken("flag.purple", dark: 0xCC99FF, light: 0x6A2DB0)

    /// Background of overlays on media (filmstrip, HUD); combine with a blur.
    public static let overlayScrim = JGColorToken("overlay.scrim", dark: 0x050608, light: 0xF3F4F7, black: 0x000000, alpha: 0.72)

    /// Every token, in documentation order.
    public static let all: [JGColorToken] = [
        bgBase, bgPanel, bgRaised, bgMedia, bgPopup,
        lineHair, lineStrong,
        textPrimary, textSecondary, textTertiary,
        accent, accentText, accentOn, accentDim,
        danger, success, warning, live,
        flagRed, flagOrange, flagYellow, flagGreen, flagBlue, flagPurple,
        overlayScrim,
    ]
}

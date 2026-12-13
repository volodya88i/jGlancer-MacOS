import CoreGraphics

/// The audio player's cover and song text for the text mode's progress and the window's size (MAC-077): Windows'
/// `ApplyLyricsLayout` and `ApplyPerspectiveLayout`, ported as they are. Nothing here animates: the mode's glide moves
/// `mode`, and a new size gives a new layout at once.
///
/// Coordinates are the player's chrome (the window's content, y down): the stage row (cover and title) starts at
/// `rowTop` under the top bar. The stage transform works in the row's own coordinates; the pane (the text column)
/// stands at `pane` and is transformed about its top left corner; the lines transform works in the pane.
public struct LyricsStageLayout: Equatable, Sendable {
    /// What the layout depends on.
    public struct Input: Equatable, Sendable {
        /// The chrome's width; the stage row's top and height in it.
        public var width: Double
        public var rowTop: Double
        public var rowHeight: Double
        /// The cover with its title box under it, and the cover's width, unscaled; the cover's middle in the row.
        public var stageHeight: Double
        public var coverWidth: Double
        public var coverMiddle: Double
        /// 0: the cover alone, flat; 1: the cover beside the text.
        public var mode: Double
        /// Settings: the text in perspective, and the cover with it.
        public var perspective: Bool
        public var coverTurns: Bool

        public init(
            width: Double, rowTop: Double, rowHeight: Double, stageHeight: Double, coverWidth: Double, coverMiddle: Double,
            mode: Double, perspective: Bool, coverTurns: Bool
        ) {
            (self.width, self.rowTop, self.rowHeight) = (width, rowTop, rowHeight)
            (self.stageHeight, self.coverWidth, self.coverMiddle) = (stageHeight, coverWidth, coverMiddle)
            (self.mode, self.perspective, self.coverTurns) = (mode, perspective, coverTurns)
        }
    }

    /// The text fades in below `top` and out above `bottom` (chrome) over `fade`, whatever line is there.
    public struct Mask: Equatable, Sendable {
        public var top: Double
        public var bottom: Double
        public var fade: Double
    }

    public var stage = JGProjection.identity
    public var stageOpacity = 1.0
    public var stageTakesPointer = true
    public var pane = CGRect.zero
    public var paneTransform = JGProjection.identity
    public var paneOpacity = 0.0
    public var paneTakesPointer = false
    public var lines = JGProjection.identity
    /// Where the line sung sits, as a share of the pane's height.
    public var anchor = Double(JGMetrics.lyricsAnchor)
    /// The lines fade at the pane's own edges (flat), or the chrome's `mask` fades them (perspective).
    public var fadesEdges = true
    public var mask: Mask?
    /// In perspective: the stage's title wraps under the cover, and a swipe changes the song at once.
    public var isPerspective = false

    public init(_ input: Input) {
        let width = input.width
        guard width > 0, input.rowHeight > 0 else { return }
        let mode = input.mode
        let narrow = width < Double(JGMetrics.lyricsWideWidth)
        // The text's opacity follows the glide in every layout: in on its second half, out on its first.
        let appear = min(max((mode - 0.25) / 0.75, 0), 1)
        paneOpacity = appear * appear * (3 - 2 * appear)
        paneTakesPointer = mode > 0.5
        isPerspective = !narrow && input.perspective
        if isPerspective {
            placeInPerspective(input)
        } else {
            placeFlat(input, narrow: narrow)
        }
    }

    /// How large the cover and the text are with the text shown.
    public static func zoom(width: Double, height: Double) -> Double {
        min(max(min(height / JGMetrics.lyricsZoomHeight, width / JGMetrics.lyricsZoomWidth), 1), JGMetrics.lyricsZoomMax)
    }

    static let top = Double(JGSpacing.m)
    static let bottomInset = Double(JGSpacing.xxl)
    static let margin = Double(JGSpacing.xl)

    /// Flat: the cover glides left, the text beside it, both as large as the window asks; narrow: the cover fades away
    /// and the text takes the middle at today's size.
    private mutating func placeFlat(_ input: Input, narrow: Bool) {
        let (width, mode, rowHeight) = (input.width, input.mode, input.rowHeight)
        let bottom = rowHeight - Self.bottomInset
        let zoom = narrow ? 1 : Self.zoom(width: width, height: rowHeight)
        let coverScale = narrow ? 1
            : min(zoom * Double(JGMetrics.lyricsCoverScale), input.stageHeight > 0 ? (bottom - Self.top) / input.stageHeight : zoom)
        let scale = 1 + (coverScale - 1) * mode
        let shift = narrow ? 0 : -width * Double(JGMetrics.lyricsCoverShift) * mode
        // Scaled about its middle (the transforms work from the top left corner, for the perspective).
        let (middleX, middleY) = (width / 2, rowHeight / 2)
        stage = .translation(-middleX, -middleY) * .scale(scale) * .translation(middleX + shift, middleY)
        stageOpacity = narrow ? 1 - mode : 1
        stageTakesPointer = !(narrow && mode > 0.5)
        let column = min(Double(JGMetrics.lyricsColumnMaxWidth), width - 2 * Self.margin)
        let left = narrow ? max(Self.margin, (width - column) / 2) : width * Double(JGMetrics.lyricsColumnStart)
        pane = CGRect(x: left, y: input.rowTop + Self.top, width: (width - left - Self.margin) / zoom, height: (bottom - Self.top) / zoom)
        paneTransform = .scale(zoom) * .translation((1 - mode) * Double(JGMetrics.lyricsSlide), 0)
    }

    /// The text's own width and scale in perspective, from the room in its half.
    private struct TextBlock {
        var column: Double
        var scale: Double
        /// Its own height above the eye line, and in all.
        var above: Double
        var height: Double
    }

    /// The cover and the text each turned about their edge nearer the window's middle, the outer edges toward the
    /// viewer: the text in the right half, the cover in the left, both as large as the window asks.
    private mutating func placeInPerspective(_ input: Input) {
        let (width, mode) = (input.width, input.mode)
        let zoom = Self.zoom(width: width, height: input.rowHeight)
        let (angle, ratio) = (JGMetrics.perspectiveAngle, JGMetrics.perspectiveRatio)
        let half = width / 2
        let room = half - 2 * Self.margin
        // The text's turning edge runs from the window's top to the stage area's bottom (under the top bar); its outer
        // side reaches past both. Both blocks share that span's eye line.
        let span = input.rowTop + input.rowHeight
        let eye = span / 2
        let text = Self.textBlock(zoom: zoom, room: room, span: span)
        let drawnWidth = PerspectiveTurn.width(angle: angle, ratio: ratio, reach: text.column, scale: text.scale)
        let left = half + (half - drawnWidth) / 2
        // The pane stays flat at the size of the lines' turning edge (its messages read plainly, never smaller than
        // today's); only the lines turn: their transform is the turn undone by the pane's.
        let flat = max(1, text.scale)
        pane = CGRect(x: left, y: eye - text.above, width: text.column, height: text.height)
        fadesEdges = false
        mask = Mask(
            top: input.rowTop + Self.top, bottom: input.rowTop + input.rowHeight - Self.bottomInset,
            fade: Double(JGMetrics.lyricsEdgeFade) * zoom
        )
        let slide = (1 - mode) * Double(JGMetrics.lyricsSlide)
        paneTransform = .translation(0, -text.above) * .scale(flat) * .translation(slide, text.above)
        let paneBack = JGProjection.translation(-slide, -text.above) * .scale(1 / flat) * .translation(0, text.above)
        lines = PerspectiveTurn.turn(PerspectiveTurn.Block(
            angle: angle * mode, ratio: 1 + (ratio - 1) * mode, reach: text.column, side: 1, scale: text.scale,
            axis: CGPoint(x: 0, y: text.above), target: CGPoint(x: slide, y: text.above)
        )) * paneBack
        placeCover(input, text: text, zoom: zoom, eye: eye)
    }

    /// The text column narrows to fit its half (the text shrinks instead below the narrowest column); its turning
    /// edge is as tall as the window's span. Sizes are given halfway across a block; its turning edge is that much
    /// smaller.
    private static func textBlock(zoom: Double, room: Double, span: Double) -> TextBlock {
        let (angle, ratio) = (JGMetrics.perspectiveAngle, JGMetrics.perspectiveRatio)
        var scale = zoom / PerspectiveTurn.middleGain(ratio)
        var column = min(Double(JGMetrics.lyricsColumnMaxWidth + 2 * JGMetrics.lyricsInset), room / (scale * cos(angle) * ratio))
        if column < JGMetrics.lyricsColumnMinWidth {
            column = JGMetrics.lyricsColumnMinWidth
            scale = room / (column * cos(angle) * ratio)
        }
        let eye = span / 2
        let above = eye / scale
        return TextBlock(column: column, scale: scale, above: above, height: above + (span - eye) / scale)
    }
}

extension LyricsStageLayout {
    /// The cover and its title, turned about the cover's right edge alike (the same convergence as the text, so its
    /// edges slope as the lines do), in the middle of the left half, as large as the window asks within the stage
    /// area and the half; or flat there ("Text").
    private mutating func placeCover(_ input: Input, text: TextBlock, zoom: Double, eye: Double) {
        let (angle, ratio, mode) = (JGMetrics.perspectiveAngle, JGMetrics.perspectiveRatio, input.mode)
        let (half, room) = (input.width / 2, input.width / 2 - 2 * Self.margin)
        let (top, bottom) = (Self.top, input.rowHeight - Self.bottomInset)
        let convergence = PerspectiveTurn.convergence(ratio: ratio, reach: text.column, scale: text.scale)
        let reach = input.coverWidth > 0 ? input.coverWidth : Double(JGMetrics.coverArtSide)
        let stageHeight = input.stageHeight > 0 ? input.stageHeight : reach
        let wanted = zoom * Double(JGMetrics.lyricsCoverScale) * JGMetrics.perspectiveCoverShare
        var (coverRatio, coverScale) = (ratio, 1.0)
        for _ in 0 ..< 8 {
            coverScale = wanted / PerspectiveTurn.middleGain(coverRatio)
            coverRatio = PerspectiveTurn.ratio(convergence: convergence, reach: reach, scale: coverScale)
        }
        let eyeInRow = eye - input.rowTop
        let axis = CGPoint(x: input.width / 2 + reach / 2, y: input.rowHeight / 2)
        let room2 = 2 * min(eyeInRow - top, bottom - eyeInRow)
        guard input.coverTurns else {
            // Flat, in the middle of the left half.
            let flatScale = min(wanted, min(room2 / stageHeight, room / reach))
            let scale = 1 + (flatScale - 1) * mode
            let middle = CGPoint(x: input.width / 2, y: input.rowHeight / 2)
            stage = .translation(-middle.x, -middle.y) * .scale(scale)
                * .translation(middle.x + (half / 2 - middle.x) * mode, middle.y + (eyeInRow - middle.y) * mode)
            anchorLine(at: input.rowTop + eyeInRow + (input.coverMiddle - middle.y) * flatScale, eye: eye, text: text)
            return
        }
        let fit = min(room2 / (stageHeight * coverRatio), room / (reach * cos(angle) * coverRatio))
        if coverScale > fit {
            coverScale = fit
            coverRatio = PerspectiveTurn.ratio(convergence: convergence, reach: reach, scale: coverScale)
        }
        let coverTo = half / 2 + PerspectiveTurn.width(angle: angle, ratio: coverRatio, reach: reach, scale: coverScale) / 2
        anchorLine(at: input.rowTop + eyeInRow + (input.coverMiddle - axis.y) * coverScale, eye: eye, text: text)
        stage = PerspectiveTurn.turn(PerspectiveTurn.Block(
            angle: angle * mode, ratio: 1 + (coverRatio - 1) * mode, reach: reach, side: -1, scale: 1 + (coverScale - 1) * mode,
            axis: axis, target: CGPoint(x: axis.x + (coverTo - axis.x) * mode, y: axis.y + (eyeInRow - axis.y) * mode)
        ))
    }

    /// The line sung is centered on `y` in the chrome (at the text's turning edge).
    private mutating func anchorLine(at y: Double, eye: Double, text: TextBlock) {
        anchor = min(max((text.above + (y - eye) / text.scale) / text.height, 0.1), 0.9)
    }
}

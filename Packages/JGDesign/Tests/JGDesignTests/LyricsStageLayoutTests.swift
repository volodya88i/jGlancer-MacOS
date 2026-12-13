import CoreGraphics
import Testing
@testable import JGDesign

/// The ported Windows layout of the cover and the song's text (MAC-077).
struct LyricsStageLayoutTests {
    private func input(width: Double = 1500, mode: Double, perspective: Bool = true, coverTurns: Bool = true) -> LyricsStageLayout.Input {
        // A row under a 44 pt top bar; a 280 pt cover with its title box under it, centered in the row.
        let rowHeight = 700.0
        return LyricsStageLayout.Input(
            width: width, rowTop: 44, rowHeight: rowHeight, stageHeight: 360, coverWidth: 280,
            coverMiddle: rowHeight / 2 - 180 + 140, mode: mode, perspective: perspective, coverTurns: coverTurns
        )
    }

    /// Where the pane's own point lands in the chrome.
    private func chrome(_ layout: LyricsStageLayout, _ point: CGPoint, lines: Bool = true) -> CGPoint {
        let inPane = lines ? layout.lines.apply(point.x, point.y) : point
        let moved = layout.paneTransform.apply(inPane.x, inPane.y)
        return CGPoint(x: moved.x + layout.pane.minX, y: moved.y + layout.pane.minY)
    }

    @Test func theCoverAloneStaysAsItIs() {
        let layout = LyricsStageLayout(input(mode: 0, perspective: false))
        #expect(layout.stage.apply(100, 200) == CGPoint(x: 100, y: 200))
        #expect(layout.paneOpacity == 0 && !layout.paneTakesPointer)
    }

    @Test func flatTheCoverGlidesLeftAndTheTextIsZoomed() {
        let layout = LyricsStageLayout(input(mode: 1, perspective: false))
        let middle = layout.stage.apply(750, 350)
        #expect(abs(middle.x - (750 - 1500 * Double(JGMetrics.lyricsCoverShift))) < 1e-6)
        #expect(abs(layout.pane.minX - 1500 * Double(JGMetrics.lyricsColumnStart)) < 1e-6, "\(layout.pane)")
        #expect(layout.fadesEdges && layout.mask == nil && !layout.isPerspective)
    }

    @Test func narrowIsNeverInPerspective() {
        let layout = LyricsStageLayout(input(width: 900, mode: 1))
        #expect(!layout.isPerspective && layout.stageOpacity == 0)
    }

    @Test func theTextTurnsAboutItsLeftEdgeOnTheEyeLine() {
        let layout = LyricsStageLayout(input(mode: 1))
        let eye = (44.0 + 700) / 2
        let above = eye - layout.pane.minY
        let edge = chrome(layout, CGPoint(x: 0, y: above))
        #expect(abs(edge.x - layout.pane.minX) < 1e-6 && abs(edge.y - eye) < 1e-6)
        // The outer edge 1.8 times as tall, the drawn text centered in the right half.
        let column = layout.pane.width
        let top = chrome(layout, CGPoint(x: column, y: above - 100))
        let bottom = chrome(layout, CGPoint(x: column, y: above + 100))
        let edgeTop = chrome(layout, CGPoint(x: 0, y: above - 100))
        let edgeBottom = chrome(layout, CGPoint(x: 0, y: above + 100))
        #expect(abs((bottom.y - top.y) / (edgeBottom.y - edgeTop.y) - JGMetrics.perspectiveRatio) < 1e-6)
        #expect(abs((edge.x + top.x) / 2 - 1500 * 0.75) < 1e-6)
        #expect(layout.mask != nil && !layout.fadesEdges)
    }

    @Test func theCoverTurnsAboutItsRightEdgeInTheLeftHalf() {
        let layout = LyricsStageLayout(input(mode: 1))
        let axisY = 350.0
        let right = layout.stage.apply(750 + 140, axisY)
        let left = layout.stage.apply(750 - 140, axisY)
        #expect(abs((left.x + right.x) / 2 - 1500 * 0.25) < 1e-6)
        let outer = layout.stage.apply(750 - 140, axisY + 100).y - layout.stage.apply(750 - 140, axisY - 100).y
        let inner = layout.stage.apply(750 + 140, axisY + 100).y - layout.stage.apply(750 + 140, axisY - 100).y
        #expect(outer > inner)
    }

    @Test func halfwayEverythingIsBetween() {
        let start = LyricsStageLayout(input(mode: 0))
        let middle = LyricsStageLayout(input(mode: 0.5))
        let end = LyricsStageLayout(input(mode: 1))
        let point = { (layout: LyricsStageLayout) in layout.stage.apply(750 - 140, 350).x }
        #expect(point(middle) < point(start) && point(middle) > point(end))
        #expect(start.paneOpacity == 0 && end.paneOpacity == 1)
    }
}

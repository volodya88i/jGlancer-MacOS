import CoreGraphics
import Testing
@testable import JGDesign

/// Windows' `PerspectiveTurnTests`, ported as they are (MAC-077).
struct PerspectiveTurnTests {
    private let angle = 0.87
    private let ratio = 1.7
    private let reach = 600.0
    private let scale = 1.5

    private func block(side: Double, scale: Double, axis: CGPoint = .zero, target: CGPoint = .zero) -> PerspectiveTurn.Block {
        PerspectiveTurn.Block(angle: angle, ratio: ratio, reach: reach, side: side, scale: scale, axis: axis, target: target)
    }

    @Test func flatOnlyMoves() {
        let flat = PerspectiveTurn.turn(PerspectiveTurn.Block(
            angle: 0, ratio: 1, reach: reach, side: 1, scale: 1, axis: CGPoint(x: 100, y: 50), target: CGPoint(x: 130, y: 40)
        ))
        #expect(flat.apply(300, 250) == CGPoint(x: 330, y: 240))
    }

    @Test(arguments: [-1.0, 1.0]) func theTurningEdgeLandsWhereAskedAtItsScale(side: Double) {
        let turn = PerspectiveTurn.turn(block(side: side, scale: scale, axis: CGPoint(x: 100, y: 50), target: CGPoint(x: 900, y: 400)))
        let point = turn.apply(100, 50)
        #expect(abs(point.x - 900) < 1e-6 && abs(point.y - 400) < 1e-6)
        let top = turn.apply(100, 50 - 100)
        #expect(abs(top.x - 900) < 1e-6 && abs(top.y - (400 - 100 * scale)) < 1e-6)
    }

    @Test(arguments: [-1.0, 1.0]) func theOuterEdgeLooksRatioTimesAsTall(side: Double) {
        let turn = PerspectiveTurn.turn(block(side: side, scale: scale))
        let top = turn.apply(side * reach, -100)
        let bottom = turn.apply(side * reach, 100)
        #expect(abs((bottom.y - top.y) - 200 * scale * ratio) < 1e-6)
        #expect(abs(top.x - side * PerspectiveTurn.width(angle: angle, ratio: ratio, reach: reach, scale: scale)) < 1e-6)
    }

    @Test func lettersGrowTowardTheOuterEdge() {
        let turn = PerspectiveTurn.turn(block(side: 1, scale: scale))
        let nearTurn = turn.apply(20, 0).x - turn.apply(0, 0).x
        let nearOuter = turn.apply(reach, 0).x - turn.apply(reach - 20, 0).x
        #expect(nearOuter > 2.5 * nearTurn)
        let middle = (turn.apply(reach / 2, 10).y - turn.apply(reach / 2, -10).y) / (20 * scale)
        #expect(abs(middle - PerspectiveTurn.middleGain(ratio)) < 1e-6)
    }

    @Test func theSameConvergenceSlopesLinesAlike() {
        let convergence = PerspectiveTurn.convergence(ratio: ratio, reach: reach, scale: scale)
        let narrowRatio = PerspectiveTurn.ratio(convergence: convergence, reach: 280, scale: 1.2)
        let wide = PerspectiveTurn.turn(block(side: 1, scale: scale))
        let narrow = PerspectiveTurn.turn(PerspectiveTurn.Block(
            angle: angle, ratio: narrowRatio, reach: 280, side: 1, scale: 1.2, axis: .zero, target: .zero
        ))
        // A line 120 drawn above the eye at the turning edge, followed 200 drawn across.
        func slope(_ projection: JGProjection, _ scale: Double) -> Double {
            let row = -120 / scale
            let start = projection.apply(0, row)
            var across = 1.0
            while projection.apply(across, row).x < 200 {
                across += 1
            }
            let end = projection.apply(across, row)
            return (end.y - start.y) / (end.x - start.x)
        }
        #expect(abs(slope(wide, scale) - slope(narrow, 1.2)) < 0.01)
        #expect(narrowRatio < ratio)
    }

    @Test func productsApplyLeftFirst() {
        let moveThenScale = JGProjection.translation(10, 0) * .scale(2)
        #expect(moveThenScale.apply(1, 0) == CGPoint(x: 22, y: 0))
    }
}

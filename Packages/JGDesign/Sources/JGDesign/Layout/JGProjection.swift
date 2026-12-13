import SwiftUI

/// A 3 × 3 projective transform for row vectors (x, y, 1), as Windows' `Projection` and SwiftUI's
/// `ProjectionTransform` (m13, m23 the perspective terms): a point maps to ((x·m11 + y·m21 + m31) / w,
/// (x·m12 + y·m22 + m32) / w) with w = x·m13 + y·m23 + m33. `first * then` applies `first` first.
public struct JGProjection: Equatable, Sendable {
    public var m11, m12, m13: Double
    public var m21, m22, m23: Double
    public var m31, m32, m33: Double

    public init(
        _ m11: Double,
        _ m12: Double,
        _ m13: Double,
        _ m21: Double,
        _ m22: Double,
        _ m23: Double,
        _ m31: Double,
        _ m32: Double,
        _ m33: Double
    ) {
        (self.m11, self.m12, self.m13) = (m11, m12, m13)
        (self.m21, self.m22, self.m23) = (m21, m22, m23)
        (self.m31, self.m32, self.m33) = (m31, m32, m33)
    }

    /// Changes nothing.
    public static let identity = JGProjection(1, 0, 0, 0, 1, 0, 0, 0, 1)

    /// Moves points by (`x`, `y`).
    public static func translation(_ x: Double, _ y: Double) -> JGProjection {
        JGProjection(1, 0, 0, 0, 1, 0, x, y, 1)
    }

    /// Scales points by `scale` about the origin.
    public static func scale(_ scale: Double) -> JGProjection {
        JGProjection(scale, 0, 0, 0, scale, 0, 0, 0, 1)
    }

    /// Where (`x`, `y`) lands.
    public func apply(_ x: Double, _ y: Double) -> CGPoint {
        let depth = x * m13 + y * m23 + m33
        return CGPoint(x: (x * m11 + y * m21 + m31) / depth, y: (x * m12 + y * m22 + m32) / depth)
    }

    /// `first`, then `then`.
    public static func * (first: JGProjection, then: JGProjection) -> JGProjection {
        let (lhs, rhs) = (first, then)
        return JGProjection(
            lhs.m11 * rhs.m11 + lhs.m12 * rhs.m21 + lhs.m13 * rhs.m31, lhs.m11 * rhs.m12 + lhs.m12 * rhs.m22 + lhs.m13 * rhs.m32,
            lhs.m11 * rhs.m13 + lhs.m12 * rhs.m23 + lhs.m13 * rhs.m33,
            lhs.m21 * rhs.m11 + lhs.m22 * rhs.m21 + lhs.m23 * rhs.m31, lhs.m21 * rhs.m12 + lhs.m22 * rhs.m22 + lhs.m23 * rhs.m32,
            lhs.m21 * rhs.m13 + lhs.m22 * rhs.m23 + lhs.m23 * rhs.m33,
            lhs.m31 * rhs.m11 + lhs.m32 * rhs.m21 + lhs.m33 * rhs.m31, lhs.m31 * rhs.m12 + lhs.m32 * rhs.m22 + lhs.m33 * rhs.m32,
            lhs.m31 * rhs.m13 + lhs.m32 * rhs.m23 + lhs.m33 * rhs.m33
        )
    }

    /// For SwiftUI's `projectionEffect` (the same layout).
    public var transform: ProjectionTransform {
        var result = ProjectionTransform()
        (result.m11, result.m12, result.m13) = (m11, m12, m13)
        (result.m21, result.m22, result.m23) = (m21, m22, m23)
        (result.m31, result.m32, result.m33) = (m31, m32, m33)
        return result
    }
}

/// A flat block turned about one of its vertical edges, the opposite (outer) edge toward the viewer, seen in a strong
/// perspective (MAC-077, Windows W-145 `PerspectiveTurn`): the outer edge looks `ratio` times as tall as the turning
/// edge, and along a line the letters grow from the turning edge outward, in height and in width.
public enum PerspectiveTurn {
    /// A block to turn.
    public struct Block: Sendable {
        /// How far the block turns (radians); 0 is flat.
        public var angle: Double
        /// How much taller the outer edge looks than the turning edge (1: as tall).
        public var ratio: Double
        /// From the turning edge to the outer edge, in the block's own units.
        public var reach: Double
        /// -1: the outer edge is left of the turning edge; 1: right of it.
        public var side: Double
        /// The block's scale at its turning edge.
        public var scale: Double
        /// The turning edge (x) and the eye's height (y), in the block's own coordinates.
        public var axis: CGPoint
        /// Where that point lands.
        public var target: CGPoint

        public init(angle: Double, ratio: Double, reach: Double, side: Double, scale: Double, axis: CGPoint, target: CGPoint) {
            (self.angle, self.ratio, self.reach, self.side, self.scale) = (angle, ratio, reach, side, scale)
            (self.axis, self.target) = (axis, target)
        }
    }

    /// The block's transform, from its own coordinates to where it is drawn.
    public static func turn(_ block: Block) -> JGProjection {
        // A point u from the turning edge comes toward the viewer with u; seen in perspective it divides by
        // w = 1 - side·k·u, which is 1 / ratio at the outer edge.
        let convergence = block.ratio > 1 && block.reach > 0 ? (1 - 1 / block.ratio) / block.reach : 0
        let turn = JGProjection(block.scale * cos(block.angle), 0, -block.side * convergence, 0, block.scale, 0, 0, 0, 1)
        return .translation(-block.axis.x, -block.axis.y) * turn * .translation(block.target.x, block.target.y)
    }

    /// How wide a turned block looks, from its turning edge to its outer edge.
    public static func width(angle: Double, ratio: Double, reach: Double, scale: Double) -> Double {
        reach * scale * cos(angle) * ratio
    }

    /// A turned block's scale halfway to its outer edge over its scale at the turning edge.
    public static func middleGain(_ ratio: Double) -> Double {
        2 * ratio / (ratio + 1)
    }

    /// How fast a turned block's lines converge, per unit drawn at its turning edge: two blocks turned by the same
    /// angle with the same convergence look turned alike.
    public static func convergence(ratio: Double, reach: Double, scale: Double) -> Double {
        ratio > 1 && reach > 0 && scale > 0 ? (1 - 1 / ratio) / (reach * scale) : 0
    }

    /// The ratio a block `reach` wide at `scale` gets from a convergence (at most 4).
    public static func ratio(convergence: Double, reach: Double, scale: Double) -> Double {
        min(maxRatio, 1 / max(1 / maxRatio, 1 - convergence * reach * scale))
    }

    private static let maxRatio = 4.0
}

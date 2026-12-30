import Foundation

/// 2D double-precision vector/point type in meters used across the entire CADCore engine.
public typealias Vec2 = SIMD2<Double>

public extension SIMD2 where Scalar == Double {
    /// Euclidean length (magnitude) in meters.
    @inlinable
    var length: Double {
        hypot(x, y)
    }

    /// Squared Euclidean length in square meters.
    @inlinable
    var lengthSquared: Double {
        x * x + y * y
    }

    /// Unit vector in the same direction, or `.zero` if degenerate.
    @inlinable
    var normalized: Vec2 {
        let len = length
        guard len > 1e-12 else { return .zero }
        return Vec2(x / len, y / len)
    }

    /// Vector rotated 90 degrees counter-clockwise (`(-y, x)`).
    @inlinable
    var perpendicularCCW: Vec2 {
        Vec2(-y, x)
    }

    /// Vector rotated 90 degrees clockwise (`(y, -x)`).
    @inlinable
    var perpendicularCW: Vec2 {
        Vec2(y, -x)
    }

    /// Polar angle in radians in `[-pi, pi]`.
    @inlinable
    var angle: Double {
        atan2(y, x)
    }

    /// Euclidean distance to `other`.
    @inlinable
    func distance(to other: Vec2) -> Double {
        hypot(other.x - x, other.y - y)
    }

    /// Squared Euclidean distance to `other`.
    @inlinable
    func distanceSquared(to other: Vec2) -> Double {
        let dx = other.x - x
        let dy = other.y - y
        return dx * dx + dy * dy
    }

    /// Midpoint between `self` and `other`.
    @inlinable
    func midpoint(to other: Vec2) -> Vec2 {
        (self + other) * 0.5
    }

    /// Dot product `x * other.x + y * other.y`.
    @inlinable
    func dot(_ other: Vec2) -> Double {
        x * other.x + y * other.y
    }

    /// 2D scalar cross product (signed area of parallelogram): `x * other.y - y * other.x`.
    @inlinable
    func cross(_ other: Vec2) -> Double {
        x * other.y - y * other.x
    }

    /// Rotates this vector by `radians` counter-clockwise around the origin.
    @inlinable
    func rotated(by radians: Double) -> Vec2 {
        let c = cos(radians)
        let s = sin(radians)
        return Vec2(x * c - y * s, x * s + y * c)
    }

    /// Linearly interpolates between `self` and `other` by `t`.
    @inlinable
    func lerp(to other: Vec2, t: Double) -> Vec2 {
        self + (other - self) * t
    }

    /// Unit vector pointing at `angleRadians` from the positive X axis.
    @inlinable
    static func unit(angleRadians: Double) -> Vec2 {
        Vec2(cos(angleRadians), sin(angleRadians))
    }
}

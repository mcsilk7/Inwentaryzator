import Foundation

public extension Point2D {
    /// Euclidean length (magnitude) of this vector from the origin.
    var length: Double {
        hypot(x, y)
    }

    /// Squared Euclidean length of this vector (avoids `sqrt` when comparing distances).
    var lengthSquared: Double {
        x * x + y * y
    }

    /// Unit-length vector in the same direction, or `.zero` if the length is zero.
    var normalized: Point2D {
        let len = length
        guard len > 0 else { return .zero }
        return Point2D(x: x / len, y: y / len)
    }

    /// Vector rotated 90 degrees counter-clockwise.
    var perpendicular: Point2D {
        Point2D(x: -y, y: x)
    }

    /// Dot product of two 2D vectors.
    func dot(_ other: Point2D) -> Double {
        x * other.x + y * other.y
    }

    /// 2D scalar cross product (determinant: `x * other.y - y * other.x`).
    func cross(_ other: Point2D) -> Double {
        x * other.y - y * other.x
    }

    static func + (lhs: Point2D, rhs: Point2D) -> Point2D {
        Point2D(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    static func - (lhs: Point2D, rhs: Point2D) -> Point2D {
        Point2D(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    static func * (lhs: Point2D, rhs: Double) -> Point2D {
        Point2D(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    static func * (lhs: Double, rhs: Point2D) -> Point2D {
        Point2D(x: lhs * rhs.x, y: lhs * rhs.y)
    }

    static func / (lhs: Point2D, rhs: Double) -> Point2D {
        Point2D(x: lhs.x / rhs, y: lhs.y / rhs)
    }

    static prefix func - (value: Point2D) -> Point2D {
        Point2D(x: -value.x, y: -value.y)
    }
}

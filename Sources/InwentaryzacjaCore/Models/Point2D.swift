import Foundation

/// A 2D point or vector in meters on the floor plane (X-Z projection).
public struct Point2D: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double

    public static let zero = Point2D(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// Euclidean distance in meters to another point.
    public func distance(to other: Point2D) -> Double {
        hypot(other.x - x, other.y - y)
    }

    /// Midpoint between this point and another point.
    public func midpoint(to other: Point2D) -> Point2D {
        Point2D(x: (x + other.x) * 0.5, y: (y + other.y) * 0.5)
    }
}

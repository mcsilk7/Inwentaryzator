import Foundation

/// Double-precision axis-aligned bounding box (AABB) in meters.
public struct Rect2D: Codable, Sendable, Hashable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public static let zero = Rect2D(minX: 0, minY: 0, maxX: 0, maxY: 0)

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = min(minX, maxX)
        self.minY = min(minY, maxY)
        self.maxX = max(minX, maxX)
        self.maxY = max(minY, maxY)
    }

    public init(center: Vec2, halfExtents: Vec2) {
        let hx = abs(halfExtents.x)
        let hy = abs(halfExtents.y)
        self.minX = center.x - hx
        self.minY = center.y - hy
        self.maxX = center.x + hx
        self.maxY = center.y + hy
    }

    public init(point: Vec2, radius: Double = 0) {
        let r = abs(radius)
        self.minX = point.x - r
        self.minY = point.y - r
        self.maxX = point.x + r
        self.maxY = point.y + r
    }

    public init(segmentStart a: Vec2, end b: Vec2, padding: Double = 0) {
        let p = abs(padding)
        self.minX = min(a.x, b.x) - p
        self.minY = min(a.y, b.y) - p
        self.maxX = max(a.x, b.x) + p
        self.maxY = max(a.y, b.y) + p
    }

    public static func enclosing(_ points: [Vec2], padding: Double = 0) -> Rect2D? {
        guard let first = points.first else { return nil }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in points.dropFirst() {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        let pad = abs(padding)
        return Rect2D(minX: minX - pad, minY: minY - pad, maxX: maxX + pad, maxY: maxY + pad)
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var center: Vec2 { Vec2((minX + maxX) * 0.5, (minY + maxY) * 0.5) }
    public var minPoint: Vec2 { Vec2(minX, minY) }
    public var maxPoint: Vec2 { Vec2(maxX, maxY) }

    public func contains(_ point: Vec2) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func intersects(_ other: Rect2D) -> Bool {
        !(other.maxX < minX || other.minX > maxX || other.maxY < minY || other.minY > maxY)
    }

    public func expanded(by margin: Double) -> Rect2D {
        Rect2D(minX: minX - margin, minY: minY - margin, maxX: maxX + margin, maxY: maxY + margin)
    }

    public func union(_ other: Rect2D) -> Rect2D {
        Rect2D(
            minX: min(minX, other.minX),
            minY: min(minY, other.minY),
            maxX: max(maxX, other.maxX),
            maxY: max(maxY, other.maxY)
        )
    }

    /// Shortest Euclidean distance from `point` to this rectangle (0 if inside).
    public func distance(to point: Vec2) -> Double {
        let dx = max(minX - point.x, 0.0, point.x - maxX)
        let dy = max(minY - point.y, 0.0, point.y - maxY)
        return hypot(dx, dy)
    }
}

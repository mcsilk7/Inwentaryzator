import Foundation

/// A single wall segment in 2D floorplan space.
public struct Wall: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var start: Point2D
    public var end: Point2D
    /// Wall thickness in meters.
    public var thickness: Double
    /// Wall height in meters.
    public var height: Double
    /// Openings located along this wall.
    public var openings: [Opening]

    public init(
        id: UUID = UUID(),
        start: Point2D,
        end: Point2D,
        thickness: Double = 0.15,
        height: Double = 2.6,
        openings: [Opening] = []
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.thickness = thickness
        self.height = height
        self.openings = openings
    }

    /// Wall segment length in meters.
    public var length: Double {
        start.distance(to: end)
    }

    /// Angle in radians relative to the positive X axis, in [-pi, pi].
    public var angle: Double {
        atan2(end.y - start.y, end.x - start.x)
    }

    /// Center point of the wall segment.
    public var midpoint: Point2D {
        start.midpoint(to: end)
    }
}

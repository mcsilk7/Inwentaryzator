import Foundation

/// Parametric architectural opening hosted along a wall (door, window, or archway).
public struct Opening: Identifiable, Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, Hashable, CaseIterable {
        case singleDoor
        case doubleDoor
        case slidingDoor
        case window
        case floorToCeilingWindow
        case archway
    }

    public enum SwingSide: String, Codable, Sendable, Hashable {
        /// Swings toward the left normal (CCW perpendicular of wall start -> end).
        case left
        /// Swings toward the right normal (CW perpendicular of wall start -> end).
        case right
    }

    public enum HingeSide: String, Codable, Sendable, Hashable {
        /// Hinge is placed at the opening edge closer to the wall's start vertex.
        case start
        /// Hinge is placed at the opening edge closer to the wall's end vertex.
        case end
    }

    public var id: UUID
    public var wallID: UUID
    public var kind: Kind
    /// Distance in meters from `wall.startVertex` to the center of this opening.
    public var offsetFromStart: Double
    /// Clear opening width in meters.
    public var width: Double
    /// Clear opening height in meters.
    public var height: Double
    /// Height from finished floor to bottom edge in meters (0 for doors, e.g. 0.85 for windows).
    public var sillHeight: Double
    public var swingSide: SwingSide
    public var hingeSide: HingeSide
    /// Opening swing angle in radians (default pi/2 = 90 degrees).
    public var swingAngleRadians: Double
    public var layerID: UUID

    public init(
        id: UUID = UUID(),
        wallID: UUID,
        kind: Kind,
        offsetFromStart: Double,
        width: Double,
        height: Double,
        sillHeight: Double = 0.0,
        swingSide: SwingSide = .left,
        hingeSide: HingeSide = .start,
        swingAngleRadians: Double = .pi / 2.0,
        layerID: UUID = Layer.defaultOpeningsID
    ) {
        self.id = id
        self.wallID = wallID
        self.kind = kind
        self.offsetFromStart = offsetFromStart
        self.width = width
        self.height = height
        self.sillHeight = sillHeight
        self.swingSide = swingSide
        self.hingeSide = hingeSide
        self.swingAngleRadians = swingAngleRadians
        self.layerID = layerID
    }
}

import Foundation

/// Architectural opening placed along a wall (door, window, or passage).
public struct Opening: Identifiable, Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, Hashable {
        case door
        case window
        case doorway
    }

    public var id: UUID
    public var kind: Kind
    /// Distance in meters from the wall's `start` point to the center of the opening.
    public var offsetFromStart: Double
    /// Opening width in meters.
    public var width: Double
    /// Opening height in meters.
    public var height: Double
    /// Distance from floor to the bottom edge in meters (0 for doors, e.g. 0.9 for windows).
    public var sillHeight: Double

    public init(
        id: UUID = UUID(),
        kind: Kind,
        offsetFromStart: Double,
        width: Double,
        height: Double,
        sillHeight: Double = 0.0
    ) {
        self.id = id
        self.kind = kind
        self.offsetFromStart = offsetFromStart
        self.width = width
        self.height = height
        self.sillHeight = sillHeight
    }
}

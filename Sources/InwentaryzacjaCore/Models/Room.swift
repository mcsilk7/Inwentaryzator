import Foundation

/// A scanned or edited room composed of wall segments.
public struct Room: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    public var walls: [Wall]

    public init(
        id: UUID = UUID(),
        name: String = "Room",
        walls: [Wall] = []
    ) {
        self.id = id
        self.name = name
        self.walls = walls
    }

    /// Total length of all walls in meters.
    public var perimeter: Double {
        walls.reduce(0) { $0 + $1.length }
    }
}

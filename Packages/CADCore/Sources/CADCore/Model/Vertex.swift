import Foundation

/// A topological vertex in the planar CAD wall graph (`CADGraph`).
public struct Vertex: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    /// Position in world space (meters).
    public var position: Vec2
    /// Whether this vertex is locked against automatic snapping/moving.
    public var isPinned: Bool

    public init(id: UUID = UUID(), position: Vec2, isPinned: Bool = false) {
        self.id = id
        self.position = position
        self.isPinned = isPinned
    }
}

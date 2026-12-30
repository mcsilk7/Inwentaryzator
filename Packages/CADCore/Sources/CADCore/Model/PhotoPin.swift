import Foundation

/// A photo annotation pin placed on the floorplan with camera viewing direction.
public struct PhotoPin: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    /// Pin position in world space (meters).
    public var position: Vec2
    /// Camera heading direction in radians (0 = +X east, pi/2 = +Y north).
    public var headingRadians: Double
    /// Relative filename inside the document bundle's `Photos/` folder.
    public var imageFilename: String
    public var note: String
    public var createdAt: Date
    public var layerID: UUID

    public init(
        id: UUID = UUID(),
        position: Vec2,
        headingRadians: Double = 0,
        imageFilename: String,
        note: String = "",
        createdAt: Date = Date(),
        layerID: UUID = Layer.defaultAnnotationsID
    ) {
        self.id = id
        self.position = position
        self.headingRadians = headingRadians
        self.imageFilename = imageFilename
        self.note = note
        self.createdAt = createdAt
        self.layerID = layerID
    }
}

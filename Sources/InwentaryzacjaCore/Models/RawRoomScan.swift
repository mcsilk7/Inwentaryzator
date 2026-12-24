import Foundation

/// Platform-independent representation of a 3D architectural surface (wall, door, window, or doorway),
/// mirroring Apple RoomPlan's `CapturedRoom.Surface` data model.
public struct RawSurface3D: Identifiable, Codable, Sendable, Hashable {
    public enum Category: String, Codable, Sendable, Hashable {
        case wall
        case door
        case window
        case doorway
    }

    public var id: UUID
    public var category: Category
    /// World-space 4x4 transform whose origin is the surface center, local X is width, local Y is height.
    public var transform: Transform3D
    /// Surface dimensions in meters: `x` = width, `y` = height, `z` = thickness/depth.
    public var dimensions: Point3D

    public init(
        id: UUID = UUID(),
        category: Category,
        transform: Transform3D,
        dimensions: Point3D
    ) {
        self.id = id
        self.category = category
        self.transform = transform
        self.dimensions = dimensions
    }
}

/// Platform-independent container for raw 3D surfaces captured by a LiDAR scan.
public struct RawRoomScan: Codable, Sendable, Hashable {
    public var name: String
    public var surfaces: [RawSurface3D]

    public init(name: String = "Scanned Room", surfaces: [RawSurface3D] = []) {
        self.name = name
        self.surfaces = surfaces
    }
}

import Foundation

/// Triangle index triple referencing a room's `boundaryPoints`.
public struct TriangleIndices: Codable, Sendable, Hashable {
    public var i0: Int
    public var i1: Int
    public var i2: Int

    public init(_ i0: Int, _ i1: Int, _ i2: Int) {
        self.i0 = i0
        self.i1 = i1
        self.i2 = i2
    }
}

/// A closed room face detected in `CADGraph` via half-edge cycle traversal.
public struct Room: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var name: String
    /// Ordered CCW vertex IDs around the room perimeter.
    public var vertexIDs: [UUID]
    /// Ordered CCW boundary coordinates in meters.
    public var boundaryPoints: [Vec2]
    /// Floor area in square meters computed via Shoelace formula.
    public var area: Double
    /// Room perimeter length in meters.
    public var perimeter: Double
    /// Centroid in meters for placing room labels.
    public var centroid: Vec2
    /// Ear-clipping triangulation indices for Metal rendering and 3D floor extrusion.
    public var triangles: [TriangleIndices]
    public var ceilingHeight: Double
    public var floorMaterial: String
    public var fillColor: CADColor
    public var layerID: UUID

    public init(
        id: UUID = UUID(),
        name: String = "Room",
        vertexIDs: [UUID],
        boundaryPoints: [Vec2],
        area: Double,
        perimeter: Double,
        centroid: Vec2,
        triangles: [TriangleIndices],
        ceilingHeight: Double = 2.65,
        floorMaterial: String = "Hardwood",
        fillColor: CADColor = .roomTint,
        layerID: UUID = Layer.defaultRoomsID
    ) {
        self.id = id
        self.name = name
        self.vertexIDs = vertexIDs
        self.boundaryPoints = boundaryPoints
        self.area = area
        self.perimeter = perimeter
        self.centroid = centroid
        self.triangles = triangles
        self.ceilingHeight = ceilingHeight
        self.floorMaterial = floorMaterial
        self.fillColor = fillColor
        self.layerID = layerID
    }
}

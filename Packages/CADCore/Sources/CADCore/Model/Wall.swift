import Foundation

/// A wall edge in the planar straight-line graph (`CADGraph`) connecting two `Vertex` nodes.
public struct Wall: Identifiable, Codable, Sendable, Hashable {
    public var id: UUID
    public var startVertexID: UUID
    public var endVertexID: UUID
    /// Wall thickness in meters (e.g., 0.12 interior partition, 0.24 structural).
    public var thickness: Double
    /// Wall height in meters (floor to ceiling).
    public var height: Double
    public var isLoadBearing: Bool
    public var layerID: UUID
    public var materialName: String

    public init(
        id: UUID = UUID(),
        startVertexID: UUID,
        endVertexID: UUID,
        thickness: Double = 0.15,
        height: Double = 2.65,
        isLoadBearing: Bool = false,
        layerID: UUID = Layer.defaultWallsID,
        materialName: String = "Drywall"
    ) {
        self.id = id
        self.startVertexID = startVertexID
        self.endVertexID = endVertexID
        self.thickness = thickness
        self.height = height
        self.isLoadBearing = isLoadBearing
        self.layerID = layerID
        self.materialName = materialName
    }
}

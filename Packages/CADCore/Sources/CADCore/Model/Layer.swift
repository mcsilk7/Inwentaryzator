import Foundation

/// Drawing layer controlling visibility, editability, color, and draw order.
public struct Layer: Identifiable, Codable, Sendable, Hashable {
    public static let defaultRoomsID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    public static let defaultWallsID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    public static let defaultOpeningsID = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    public static let defaultElectricalID = UUID(uuidString: "00000000-0000-0000-0000-000000000004")!
    public static let defaultPlumbingID = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
    public static let defaultFurnitureID = UUID(uuidString: "00000000-0000-0000-0000-000000000006")!
    public static let defaultAnnotationsID = UUID(uuidString: "00000000-0000-0000-0000-000000000007")!

    public var id: UUID
    public var name: String
    public var isVisible: Bool
    public var isLocked: Bool
    public var color: CADColor
    public var zOrder: Int

    public init(
        id: UUID = UUID(),
        name: String,
        isVisible: Bool = true,
        isLocked: Bool = false,
        color: CADColor = .black,
        zOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.color = color
        self.zOrder = zOrder
    }

    public static func defaultLayers() -> [Layer] {
        [
            Layer(id: defaultRoomsID, name: "Rooms", color: .roomTint, zOrder: 0),
            Layer(id: defaultWallsID, name: "Walls", color: .wallFill, zOrder: 10),
            Layer(id: defaultOpeningsID, name: "Doors & Windows", color: .doorGreen, zOrder: 20),
            Layer(id: defaultFurnitureID, name: "Furniture", color: .furnitureSlate, zOrder: 30),
            Layer(id: defaultPlumbingID, name: "Plumbing & HVAC", color: .plumbingCyan, zOrder: 40),
            Layer(id: defaultElectricalID, name: "Electrical", color: .electricalAmber, zOrder: 50),
            Layer(id: defaultAnnotationsID, name: "Annotations & Photos", color: .annotationRed, zOrder: 60)
        ]
    }
}

import Foundation

/// Vector architectural/MEP/furniture symbol placed on the 2D floorplan.
public struct Symbol: Identifiable, Codable, Sendable, Hashable {
    public enum Category: String, Codable, Sendable, Hashable, CaseIterable {
        case electrical
        case plumbing
        case hvac
        case furniture
    }

    public enum Kind: String, Codable, Sendable, Hashable, CaseIterable {
        // Electrical
        case powerOutlet
        case doubleOutlet
        case lightSwitch
        case ceilingLight
        case distributionPanel
        // Plumbing
        case sink
        case toilet
        case shower
        case bathtub
        case waterHeater
        // HVAC
        case radiator
        case acUnit
        // Furniture (also mapped from RoomPlan objects)
        case bed
        case sofa
        case table
        case chair
        case cabinet
        case refrigerator
        case stove
        case washer

        public var category: Category {
            switch self {
            case .powerOutlet, .doubleOutlet, .lightSwitch, .ceilingLight, .distributionPanel:
                return .electrical
            case .sink, .toilet, .shower, .bathtub, .waterHeater:
                return .plumbing
            case .radiator, .acUnit:
                return .hvac
            case .bed, .sofa, .table, .chair, .cabinet, .refrigerator, .stove, .washer:
                return .furniture
            }
        }

        /// Default physical footprint `(width, depth)` in meters.
        public var defaultSizeMeters: Vec2 {
            switch self {
            case .powerOutlet, .doubleOutlet, .lightSwitch: return Vec2(0.18, 0.18)
            case .ceilingLight: return Vec2(0.30, 0.30)
            case .distributionPanel: return Vec2(0.45, 0.20)
            case .sink: return Vec2(0.60, 0.50)
            case .toilet: return Vec2(0.40, 0.65)
            case .shower: return Vec2(0.90, 0.90)
            case .bathtub: return Vec2(1.70, 0.75)
            case .waterHeater: return Vec2(0.50, 0.50)
            case .radiator: return Vec2(1.00, 0.14)
            case .acUnit: return Vec2(0.85, 0.25)
            case .bed: return Vec2(1.60, 2.00)
            case .sofa: return Vec2(2.10, 0.90)
            case .table: return Vec2(1.40, 0.85)
            case .chair: return Vec2(0.50, 0.50)
            case .cabinet: return Vec2(1.00, 0.60)
            case .refrigerator: return Vec2(0.65, 0.65)
            case .stove: return Vec2(0.60, 0.60)
            case .washer: return Vec2(0.60, 0.60)
            }
        }

        public var defaultLayerID: UUID {
            switch category {
            case .electrical: return Layer.defaultElectricalID
            case .plumbing, .hvac: return Layer.defaultPlumbingID
            case .furniture: return Layer.defaultFurnitureID
            }
        }
    }

    public var id: UUID
    public var kind: Kind
    /// Center position in world space (meters).
    public var position: Vec2
    /// Counter-clockwise rotation in radians.
    public var rotationRadians: Double
    /// Physical footprint `(width, depth)` in meters.
    public var size: Vec2
    public var label: String
    public var layerID: UUID

    public init(
        id: UUID = UUID(),
        kind: Kind,
        position: Vec2,
        rotationRadians: Double = 0,
        size: Vec2? = nil,
        label: String = "",
        layerID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.position = position
        self.rotationRadians = rotationRadians
        self.size = size ?? kind.defaultSizeMeters
        self.label = label
        self.layerID = layerID ?? kind.defaultLayerID
    }
}

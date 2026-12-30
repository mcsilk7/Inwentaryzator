import Foundation
import CADCore

/// 3D point/vector in meters (right-handed Y-up coordinate system matching ARKit / RoomPlan).
public struct ScanPoint3D: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var z: Double

    public static let zero = ScanPoint3D(x: 0, y: 0, z: 0)

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// Projects onto the 2D floor plane (X-Z -> (x, -z), preserving right-handed CAD orientation).
    public func projectedXZ() -> Vec2 {
        Vec2(x, -z)
    }
}

/// Platform-independent column-major 4x4 transform matrix (matching `simd_float4x4`).
public struct ScanTransform3D: Codable, Sendable, Hashable {
    public var columns: [[Double]]

    public static let identity = ScanTransform3D(
        columns: [
            [1, 0, 0, 0],
            [0, 1, 0, 0],
            [0, 0, 1, 0],
            [0, 0, 0, 1]
        ]
    )

    public init(columns: [[Double]]) {
        precondition(columns.count == 4 && columns.allSatisfy { $0.count == 4 })
        self.columns = columns
    }

    public static func translationAndYaw(
        x: Double,
        y: Double = 0,
        z: Double,
        yawRadians: Double = 0
    ) -> ScanTransform3D {
        let c = cos(yawRadians)
        let s = sin(yawRadians)
        return ScanTransform3D(
            columns: [
                [c, 0, -s, 0],
                [0, 1, 0, 0],
                [s, 0, c, 0],
                [x, y, z, 1]
            ]
        )
    }

    public var translation: ScanPoint3D {
        ScanPoint3D(x: columns[3][0], y: columns[3][1], z: columns[3][2])
    }

    /// Extracts yaw rotation around +Y axis projected onto 2D CAD space.
    public var yawRadians2D: Double {
        let localX = Vec2(columns[0][0], -columns[0][2])
        return localX.angle
    }

    public func transformPoint(_ p: ScanPoint3D) -> ScanPoint3D {
        let rx = columns[0][0] * p.x + columns[1][0] * p.y + columns[2][0] * p.z + columns[3][0]
        let ry = columns[0][1] * p.x + columns[1][1] * p.y + columns[2][1] * p.z + columns[3][1]
        let rz = columns[0][2] * p.x + columns[1][2] * p.y + columns[2][2] * p.z + columns[3][2]
        return ScanPoint3D(x: rx, y: ry, z: rz)
    }
}

/// Platform-independent surface captured by RoomPlan (`walls`, `doors`, `windows`, `openings`).
public struct RawCapturedSurface: Identifiable, Codable, Sendable, Hashable {
    public enum Category: String, Codable, Sendable, Hashable {
        case wall
        case door
        case window
        case opening
    }

    public var id: UUID
    public var category: Category
    public var transform: ScanTransform3D
    public var dimensions: ScanPoint3D
    /// Optional index of the room/section this surface belongs to (used for multi-room partition merging).
    public var roomIndex: Int

    public init(
        id: UUID = UUID(),
        category: Category,
        transform: ScanTransform3D,
        dimensions: ScanPoint3D,
        roomIndex: Int = 0
    ) {
        self.id = id
        self.category = category
        self.transform = transform
        self.dimensions = dimensions
        self.roomIndex = roomIndex
    }
}

/// Platform-independent 3D object captured by RoomPlan (`CapturedRoom.Object`).
public struct RawCapturedObject: Identifiable, Codable, Sendable, Hashable {
    public enum Category: String, Codable, Sendable, Hashable {
        case bed
        case sofa
        case table
        case chair
        case storage
        case refrigerator
        case stove
        case washerDryer
        case bathtub
        case toilet
        case sink
        case fireplace
        case television
        case dishwasher
        case oven
        case unknown
    }

    public var id: UUID
    public var category: Category
    public var transform: ScanTransform3D
    public var dimensions: ScanPoint3D

    public init(
        id: UUID = UUID(),
        category: Category,
        transform: ScanTransform3D,
        dimensions: ScanPoint3D
    ) {
        self.id = id
        self.category = category
        self.transform = transform
        self.dimensions = dimensions
    }
}

/// Complete platform-independent capture payload (supports single `CapturedRoom` or multi-room `CapturedStructure`).
public struct RawCapturedStructure: Codable, Sendable, Hashable {
    public var name: String
    public var surfaces: [RawCapturedSurface]
    public var objects: [RawCapturedObject]

    public init(
        name: String = "Scanned Floorplan",
        surfaces: [RawCapturedSurface] = [],
        objects: [RawCapturedObject] = []
    ) {
        self.name = name
        self.surfaces = surfaces
        self.objects = objects
    }
}

/// Generates realistic multi-room synthetic captures (with realistic LiDAR angular/corner noise)
/// for simulator preview, non-LiDAR fallback, and automated testing.
public enum SampleScanFactory {
    public static func makeDemoTwoRoomApartment() -> RawCapturedStructure {
        let h = 2.65
        let cy = h * 0.5
        let deg = Double.pi / 180.0

        // Room 0: Living Room (0..5m x 0..4m) with subtle 2-degree LiDAR drift and 8cm corner gaps.
        // Room 1: Bedroom (5.18..8.68m x 0..4m) separated by an 18cm double-scanned partition wall.
        let surfaces: [RawCapturedSurface] = [
            // Room 0 walls
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 2.50, y: cy, z: 0.00, yawRadians: 1.8 * deg), dimensions: ScanPoint3D(x: 4.90, y: h, z: 0.05), roomIndex: 0),
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 5.00, y: cy, z: -2.00, yawRadians: (90.0 - 1.5) * deg), dimensions: ScanPoint3D(x: 3.90, y: h, z: 0.05), roomIndex: 0),
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 2.50, y: cy, z: -4.00, yawRadians: (180.0 + 1.2) * deg), dimensions: ScanPoint3D(x: 4.90, y: h, z: 0.05), roomIndex: 0),
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 0.00, y: cy, z: -2.00, yawRadians: (-90.0 + 2.0) * deg), dimensions: ScanPoint3D(x: 3.90, y: h, z: 0.05), roomIndex: 0),

            // Room 1 walls (west wall at x = 5.18 is parallel to Room 0 east wall at x = 5.00 -> merges into 1 partition wall!)
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 6.93, y: cy, z: 0.00, yawRadians: -1.5 * deg), dimensions: ScanPoint3D(x: 3.42, y: h, z: 0.05), roomIndex: 1),
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 8.68, y: cy, z: -2.00, yawRadians: (90.0 + 1.8) * deg), dimensions: ScanPoint3D(x: 3.90, y: h, z: 0.05), roomIndex: 1),
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 6.93, y: cy, z: -4.00, yawRadians: (180.0 - 1.0) * deg), dimensions: ScanPoint3D(x: 3.42, y: h, z: 0.05), roomIndex: 1),
            RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 5.18, y: cy, z: -2.00, yawRadians: (-90.0 - 1.2) * deg), dimensions: ScanPoint3D(x: 3.90, y: h, z: 0.05), roomIndex: 1),

            // Entry door on Room 0 south wall
            RawCapturedSurface(category: .door, transform: .translationAndYaw(x: 1.40, y: 1.025, z: 0.02, yawRadians: 0), dimensions: ScanPoint3D(x: 0.90, y: 2.05, z: 0.05), roomIndex: 0),
            // Interior door in the shared partition wall
            RawCapturedSurface(category: .door, transform: .translationAndYaw(x: 5.08, y: 1.025, z: -1.60, yawRadians: 90.0 * deg), dimensions: ScanPoint3D(x: 0.85, y: 2.05, z: 0.05), roomIndex: 0),
            // Window on Room 0 north wall
            RawCapturedSurface(category: .window, transform: .translationAndYaw(x: 2.50, y: 1.55, z: -3.98, yawRadians: 180.0 * deg), dimensions: ScanPoint3D(x: 1.80, y: 1.40, z: 0.05), roomIndex: 0),
            // Window on Room 1 north wall
            RawCapturedSurface(category: .window, transform: .translationAndYaw(x: 6.90, y: 1.55, z: -3.98, yawRadians: 180.0 * deg), dimensions: ScanPoint3D(x: 1.40, y: 1.40, z: 0.05), roomIndex: 1)
        ]

        let objects: [RawCapturedObject] = [
            RawCapturedObject(category: .sofa, transform: .translationAndYaw(x: 2.4, y: 0.45, z: -3.1, yawRadians: 0), dimensions: ScanPoint3D(x: 2.1, y: 0.85, z: 0.9)),
            RawCapturedObject(category: .table, transform: .translationAndYaw(x: 2.4, y: 0.38, z: -1.8, yawRadians: 0), dimensions: ScanPoint3D(x: 1.2, y: 0.75, z: 0.7)),
            RawCapturedObject(category: .bed, transform: .translationAndYaw(x: 7.4, y: 0.30, z: -2.2, yawRadians: 90.0 * deg), dimensions: ScanPoint3D(x: 1.6, y: 0.60, z: 2.0))
        ]

        return RawCapturedStructure(name: "Apartament Demo (2 pokoje)", surfaces: surfaces, objects: objects)
    }
}

import Foundation
import Testing
@testable import InwentaryzacjaCore

@Suite("3D-to-2D Projection (RoomProjector)")
struct RoomProjectorTests {
    private let tolerance = 1e-6

    @Test("Point3D projects X-Z plane preserving right-handed 2D orientation")
    func point3DProjection() {
        let p = Point3D(x: 2.5, y: 1.4, z: -3.0)
        let projected = p.projectedToFloor2D()

        #expect(abs(projected.x - 2.5) < tolerance)
        #expect(abs(projected.y - 3.0) < tolerance)
    }

    @Test("Transform3D translation and yaw transforms local wall endpoints")
    func transform3DYaw() {
        // Wall centered at (0, 1.3, 0), rotated +90 deg around Y (local +X points toward -Z, i.e. +Y in 2D)
        let t = Transform3D.translationAndYaw(x: 5.0, y: 1.3, z: -2.0, yawRadians: .pi / 2.0)
        let start2D = t.transformPoint(Point3D(x: -2.0, y: 0, z: 0)).projectedToFloor2D()
        let end2D = t.transformPoint(Point3D(x: 2.0, y: 0, z: 0)).projectedToFloor2D()

        #expect(abs(start2D.x - 5.0) < tolerance)
        #expect(abs(start2D.y - 0.0) < tolerance)
        #expect(abs(end2D.x - 5.0) < tolerance)
        #expect(abs(end2D.y - 4.0) < tolerance)
    }

    @Test("RoomProjector converts a mock 3D RoomPlan scan into a closed 2D room with openings")
    func projectMockRoomPlanScan() {
        let wallHeight = 2.6
        let wallCenterY = wallHeight * 0.5 // floor at y = 0

        // 5m x 4m room in 3D (X: 0..5, Z: 0..-4 -> 2D X: 0..5, Y: 0..4) with 6 cm corner gaps
        let southWall = RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 2.5, y: wallCenterY, z: 0.0, yawRadians: 0),
            dimensions: Point3D(x: 4.94, y: wallHeight, z: 0.15)
        )
        let eastWall = RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 5.0, y: wallCenterY, z: -2.0, yawRadians: .pi / 2.0),
            dimensions: Point3D(x: 3.94, y: wallHeight, z: 0.15)
        )
        let northWall = RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 2.5, y: wallCenterY, z: -4.0, yawRadians: .pi),
            dimensions: Point3D(x: 4.94, y: wallHeight, z: 0.15)
        )
        let westWall = RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 0.0, y: wallCenterY, z: -2.0, yawRadians: -.pi / 2.0),
            dimensions: Point3D(x: 3.94, y: wallHeight, z: 0.15)
        )

        // Door on south wall at x = 1.5, resting on floor (height 2.0 -> center y = 1.0)
        let door = RawSurface3D(
            category: .door,
            transform: .translationAndYaw(x: 1.5, y: 1.0, z: 0.02, yawRadians: 0),
            dimensions: Point3D(x: 0.9, y: 2.0, z: 0.05)
        )

        // Window on east wall at z = -2.0 (2D y = 2.0), sill at 0.9m, height 1.2m -> center y = 1.5
        let window = RawSurface3D(
            category: .window,
            transform: .translationAndYaw(x: 4.98, y: 1.5, z: -2.0, yawRadians: .pi / 2.0),
            dimensions: Point3D(x: 1.4, y: 1.2, z: 0.05)
        )

        let scan = RawRoomScan(
            name: "Office",
            surfaces: [southWall, eastWall, northWall, westWall, door, window]
        )

        let room = RoomProjector.project(scan: scan)

        #expect(room.name == "Office")
        #expect(room.walls.count == 4)
        #expect(abs(room.area() - 20.0) < 1e-4)
        #expect(abs(room.perimeter - 18.0) < 1e-4)

        let projectedSouth = room.walls[0]
        #expect(projectedSouth.openings.count == 1)
        #expect(projectedSouth.openings[0].kind == .door)
        #expect(abs(projectedSouth.openings[0].offsetFromStart - 1.5) < 1e-3)
        #expect(abs(projectedSouth.openings[0].sillHeight - 0.0) < 1e-3)

        let projectedEast = room.walls[1]
        #expect(projectedEast.openings.count == 1)
        #expect(projectedEast.openings[0].kind == .window)
        #expect(abs(projectedEast.openings[0].offsetFromStart - 2.0) < 1e-3)
        #expect(abs(projectedEast.openings[0].sillHeight - 0.9) < 1e-3)
    }

    @Test("RawRoomScan Codable round-trip")
    func rawRoomScanCodable() throws {
        let scan = RawRoomScan(
            name: "Studio",
            surfaces: [
                RawSurface3D(
                    category: .wall,
                    transform: .translationAndYaw(x: 1, y: 1.3, z: -2, yawRadians: 0.5),
                    dimensions: Point3D(x: 3.5, y: 2.6, z: 0.15)
                )
            ]
        )

        let data = try JSONEncoder().encode(scan)
        let decoded = try JSONDecoder().decode(RawRoomScan.self, from: data)
        #expect(decoded == scan)
    }
}

#if canImport(RoomPlan)
import Foundation
import RoomPlan
import simd
import InwentaryzacjaCore

/// Adapter converting Apple RoomPlan `CapturedRoom` data into `InwentaryzacjaCore` models.
public enum RoomPlanAdapter {
    /// Converts a `CapturedRoom` into a platform-independent `RawRoomScan`.
    public static func makeRawScan(from capturedRoom: CapturedRoom, name: String = "Scanned Room") -> RawRoomScan {
        var surfaces: [RawSurface3D] = []

        surfaces.append(contentsOf: capturedRoom.walls.map { makeSurface(from: $0, category: .wall) })
        surfaces.append(contentsOf: capturedRoom.doors.map { makeSurface(from: $0, category: .door) })
        surfaces.append(contentsOf: capturedRoom.windows.map { makeSurface(from: $0, category: .window) })
        surfaces.append(contentsOf: capturedRoom.openings.map { makeSurface(from: $0, category: .doorway) })

        return RawRoomScan(name: name, surfaces: surfaces)
    }

    /// Projects a `CapturedRoom` directly into a 2D `Room` using `RoomProjector`.
    public static func makeRoom(
        from capturedRoom: CapturedRoom,
        name: String = "Scanned Room",
        options: RoomProjector.Options = RoomProjector.Options()
    ) -> Room {
        let rawScan = makeRawScan(from: capturedRoom, name: name)
        return RoomProjector.project(scan: rawScan, options: options)
    }

    private static func makeSurface(
        from surface: CapturedRoom.Surface,
        category: RawSurface3D.Category
    ) -> RawSurface3D {
        let m = surface.transform
        let transform = Transform3D(
            columns: [
                [Double(m.columns.0.x), Double(m.columns.0.y), Double(m.columns.0.z), Double(m.columns.0.w)],
                [Double(m.columns.1.x), Double(m.columns.1.y), Double(m.columns.1.z), Double(m.columns.1.w)],
                [Double(m.columns.2.x), Double(m.columns.2.y), Double(m.columns.2.z), Double(m.columns.2.w)],
                [Double(m.columns.3.x), Double(m.columns.3.y), Double(m.columns.3.z), Double(m.columns.3.w)]
            ]
        )
        let dimensions = Point3D(
            x: Double(surface.dimensions.x),
            y: Double(surface.dimensions.y),
            z: Double(surface.dimensions.z)
        )
        return RawSurface3D(
            id: surface.identifier,
            category: category,
            transform: transform,
            dimensions: dimensions
        )
    }
}
#endif

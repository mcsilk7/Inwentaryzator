import Foundation
import Testing
@testable import InwentaryzacjaCore

@Suite("CornerSnapper & RoomGeometry")
struct RoomGeometryTests {
    private let tolerance = 1e-6

    @Test("CornerSnapper closes gaps and overshoots in a noisy rectangular scan")
    func snapNoisyRectangle() {
        // 5m x 4m room with 8-10 cm corner gaps and slight overshoots
        let rawRoom = Room(
            name: "Scanned Bedroom",
            walls: [
                Wall(start: Point2D(x: 0.08, y: 0.0), end: Point2D(x: 4.92, y: 0.0)),
                Wall(start: Point2D(x: 5.0, y: 0.06), end: Point2D(x: 5.0, y: 4.05)),
                Wall(start: Point2D(x: 4.95, y: 4.0), end: Point2D(x: -0.05, y: 4.0)),
                Wall(start: Point2D(x: 0.0, y: 3.93), end: Point2D(x: 0.0, y: 0.07))
            ]
        )

        // Before snapping, gaps exceed default 5 cm tolerance so area is 0
        #expect(abs(rawRoom.area(tolerance: 0.05) - 0.0) < tolerance)

        let snapped = rawRoom.withSnappedCorners(maxSnapDistance: 0.25)
/*  */
        // After snapping, all corners meet cleanly at exact 5x4 rectangle (20 m^2)
        #expect(snapped.floorVertices().count == 4)
        #expect(abs(snapped.area() - 20.0) < tolerance)
        #expect(abs(snapped.perimeter - 18.0) < tolerance)
    }

    @Test("CornerSnapper preserves physical world position of openings when wall start shifts")
    func snapPreservesOpeningWorldPosition() {
        // Wall 1 starts at x = 0.10 with a door at offset 1.50 (world x = 1.60).
        // Wall 2 lies on x = 0.00, so snapping extends Wall 1 start backwards to (0, 0).
        let door = Opening(kind: .door, offsetFromStart: 1.5, width: 0.9, height: 2.05)
        let wall1 = Wall(
            start: Point2D(x: 0.10, y: 0.0),
            end: Point2D(x: 4.0, y: 0.0),
            openings: [door]
        )
        let wall2 = Wall(
            start: Point2D(x: 0.0, y: 3.0),
            end: Point2D(x: 0.0, y: 0.08)
        )

        let snapped = CornerSnapper.snap(walls: [wall1, wall2], maxSnapDistance: 0.25)

        #expect(abs(snapped[0].start.x - 0.0) < tolerance)
        #expect(abs(snapped[0].start.y - 0.0) < tolerance)
        // New offset from (0, 0) should be 1.60 so the door stays at world x = 1.60
        #expect(abs(snapped[0].openings[0].offsetFromStart - 1.6) < tolerance)
    }

    @Test("CornerSnapper snaps nearly parallel walls to midpoint")
    func snapNearlyParallelWalls() {
        let w1 = Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 2.0, y: 0.0))
        let w2 = Wall(start: Point2D(x: 2.1, y: 0.02), end: Point2D(x: 4.0, y: 0.04))

        let snapped = CornerSnapper.snap(walls: [w1, w2], maxSnapDistance: 0.25)

        #expect(abs(snapped[0].end.x - 2.05) < tolerance)
        #expect(abs(snapped[0].end.y - 0.01) < tolerance)
        #expect(snapped[0].end == snapped[1].start)
    }

    @Test("RoomGeometry extracts closed boundary from shuffled and reversed walls (L-shape)")
    func unorderedReversedLShapeRoom() {
        // L-shape: 4x4 minus 2x2 = 12 m^2, with shuffled order and some walls reversed
        let walls = [
            Wall(start: Point2D(x: 2, y: 2), end: Point2D(x: 4, y: 2)), // reversed
            Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 4, y: 0)),
            Wall(start: Point2D(x: 0, y: 4), end: Point2D(x: 2, y: 4)), // reversed
            Wall(start: Point2D(x: 4, y: 0), end: Point2D(x: 4, y: 2)),
            Wall(start: Point2D(x: 0, y: 4), end: Point2D(x: 0, y: 0)),
            Wall(start: Point2D(x: 2, y: 2), end: Point2D(x: 2, y: 4))
        ]
        let room = Room(name: "L-Shaped Hall", walls: walls)

        #expect(room.floorVertices().count == 6)
        #expect(abs(room.area() - 12.0) < tolerance)
    }

    @Test("Open wall chain returns empty boundary and zero area")
    func openRoomReturnsZeroArea() {
        let openRoom = Room(
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 4, y: 0)),
                Wall(start: Point2D(x: 4, y: 0), end: Point2D(x: 4, y: 3)),
                Wall(start: Point2D(x: 4, y: 3), end: Point2D(x: 0, y: 3))
            ]
        )

        #expect(openRoom.floorVertices().isEmpty)
        #expect(abs(openRoom.area() - 0.0) < tolerance)
    }

    @Test("Corner angles for rectangle and 3-4-5 right triangle")
    func cornerAngles() {
        let rect = Room(
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 4, y: 0)),
                Wall(start: Point2D(x: 4, y: 0), end: Point2D(x: 4, y: 3)),
                Wall(start: Point2D(x: 4, y: 3), end: Point2D(x: 0, y: 3)),
                Wall(start: Point2D(x: 0, y: 3), end: Point2D(x: 0, y: 0))
            ]
        )
        let rectAngles = rect.cornerAngles()
        #expect(rectAngles.count == 4)
        for corner in rectAngles {
            #expect(abs(corner.angleDegrees - 90.0) < 1e-6)
        }

        let triangle = Room(
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 3, y: 0)),
                Wall(start: Point2D(x: 3, y: 0), end: Point2D(x: 0, y: 4)),
                Wall(start: Point2D(x: 0, y: 4), end: Point2D(x: 0, y: 0))
            ]
        )
        let triAngles = triangle.cornerAngles()
        #expect(triAngles.count == 3)
        let sumDegrees = triAngles.reduce(0.0) { $0 + $1.angleDegrees }
        #expect(abs(sumDegrees - 180.0) < 1e-6)
        #expect(triAngles.contains { abs($0.angleDegrees - 90.0) < 1e-6 })
    }
}

import XCTest
@testable import CADCore

final class CycleDetectorTests: XCTestCase {
    private let eps = 1e-5

    private func triangulatedArea(of room: Room) -> Double {
        room.triangles.reduce(0.0) { acc, t in
            let a = room.boundaryPoints[t.i0]
            let b = room.boundaryPoints[t.i1]
            let c = room.boundaryPoints[t.i2]
            return acc + 0.5 * abs((b - a).cross(c - a))
        }
    }

    func testSingleRectangularRoomDetectionAndTriangulation() {
        var graph = CADGraph()
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(5, 0))
        _ = graph.addWall(from: Vec2(5, 0), to: Vec2(5, 4))
        _ = graph.addWall(from: Vec2(5, 4), to: Vec2(0, 4))
        _ = graph.addWall(from: Vec2(0, 4), to: Vec2(0, 0))

        let rooms = CycleDetector.detectRooms(in: graph)
        XCTAssertEqual(rooms.count, 1)

        let room = rooms[0]
        XCTAssertEqual(room.area, 20.0, accuracy: eps)
        XCTAssertEqual(room.perimeter, 18.0, accuracy: eps)
        XCTAssertEqual(room.centroid.x, 2.5, accuracy: eps)
        XCTAssertEqual(room.centroid.y, 2.0, accuracy: eps)
        XCTAssertEqual(room.triangles.count, 2)
        XCTAssertEqual(triangulatedArea(of: room), 20.0, accuracy: eps)
    }

    func testConcaveLShapedRoomEarClippingAndArea() {
        var graph = CADGraph()
        // 6 x 4.5 minus 2.5 x 2.0 cutout = 27 - 5 = 22.0 m^2.
        let pts = [
            Vec2(0, 0), Vec2(6, 0), Vec2(6, 2.5),
            Vec2(3.5, 2.5), Vec2(3.5, 4.5), Vec2(0, 4.5)
        ]
        for i in 0..<pts.count {
            _ = graph.addWall(from: pts[i], to: pts[(i + 1) % pts.count])
        }

        let rooms = CycleDetector.detectRooms(in: graph)
        XCTAssertEqual(rooms.count, 1)
        let room = rooms[0]

        XCTAssertEqual(room.area, 22.0, accuracy: eps)
        XCTAssertEqual(room.perimeter, 21.0, accuracy: eps)
        XCTAssertEqual(room.triangles.count, 4) // n - 2 = 6 - 2 = 4 triangles
        XCTAssertEqual(triangulatedArea(of: room), 22.0, accuracy: eps)
    }

    func testTwoAdjacentRoomsWithSharedPartitionWall() {
        var graph = CADGraph()
        // Outer 5m x 4m rectangle (20 m^2) split by an interior vertical wall at x = 3m -> 12 m^2 + 8 m^2.
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(5, 0))
        _ = graph.addWall(from: Vec2(5, 0), to: Vec2(5, 4))
        _ = graph.addWall(from: Vec2(5, 4), to: Vec2(0, 4))
        _ = graph.addWall(from: Vec2(0, 4), to: Vec2(0, 0))
        _ = graph.addWall(from: Vec2(3, 0), to: Vec2(3, 4))

        let rooms = CycleDetector.detectRooms(in: graph)
        XCTAssertEqual(rooms.count, 2)

        let areas = rooms.map(\.area).sorted()
        XCTAssertEqual(areas[0], 8.0, accuracy: eps)
        XCTAssertEqual(areas[1], 12.0, accuracy: eps)
        XCTAssertEqual(rooms.reduce(0.0) { $0 + triangulatedArea(of: $1) }, 20.0, accuracy: eps)
    }

    func testDanglingSpurWallInsideClosedRoomDoesNotBreakDetection() {
        var graph = CADGraph()
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(4, 0))
        _ = graph.addWall(from: Vec2(4, 0), to: Vec2(4, 4))
        _ = graph.addWall(from: Vec2(4, 4), to: Vec2(0, 4))
        _ = graph.addWall(from: Vec2(0, 4), to: Vec2(0, 0))
        // Dangling spur protruding 1.5m into the room
        _ = graph.addWall(from: Vec2(2, 0), to: Vec2(2, 1.5))

        let rooms = CycleDetector.detectRooms(in: graph)
        XCTAssertEqual(rooms.count, 1)
        XCTAssertEqual(rooms[0].area, 16.0, accuracy: eps)
    }

    func testOpenWallChainProducesZeroRooms() {
        var graph = CADGraph()
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(4, 0))
        _ = graph.addWall(from: Vec2(4, 0), to: Vec2(4, 3))
        _ = graph.addWall(from: Vec2(4, 3), to: Vec2(0, 3))

        let rooms = CycleDetector.detectRooms(in: graph)
        XCTAssertTrue(rooms.isEmpty)
    }
}

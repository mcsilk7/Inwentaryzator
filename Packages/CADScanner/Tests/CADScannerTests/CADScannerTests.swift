import XCTest
@testable import CADCore
@testable import CADScanner

final class CADScannerTests: XCTestCase {
    private let deg = Double.pi / 180.0

    func testNoisySingleRoomScanAlignsManhattanClosesGapsAndMapsOpeningsAndObjects() throws {
        let h = 2.60
        let cy = h * 0.5

        // 5m x 4m room with +/- 2.5 deg rotational jitter and 10 cm corner gaps.
        let scan = RawCapturedStructure(
            name: "Noisy Office",
            surfaces: [
                RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 2.5, y: cy, z: 0.0, yawRadians: 2.5 * deg), dimensions: ScanPoint3D(x: 4.88, y: h, z: 0.15)),
                RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 5.0, y: cy, z: -2.0, yawRadians: (90.0 - 2.2) * deg), dimensions: ScanPoint3D(x: 3.88, y: h, z: 0.15)),
                RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 2.5, y: cy, z: -4.0, yawRadians: (180.0 + 2.8) * deg), dimensions: ScanPoint3D(x: 4.88, y: h, z: 0.15)),
                RawCapturedSurface(category: .wall, transform: .translationAndYaw(x: 0.0, y: cy, z: -2.0, yawRadians: (-90.0 - 2.0) * deg), dimensions: ScanPoint3D(x: 3.88, y: h, z: 0.15)),
                RawCapturedSurface(category: .door, transform: .translationAndYaw(x: 1.5, y: 1.025, z: 0.02, yawRadians: 0), dimensions: ScanPoint3D(x: 0.90, y: 2.05, z: 0.05)),
                RawCapturedSurface(category: .window, transform: .translationAndYaw(x: 4.98, y: 1.55, z: -2.0, yawRadians: 90.0 * deg), dimensions: ScanPoint3D(x: 1.40, y: 1.30, z: 0.05))
            ],
            objects: [
                RawCapturedObject(category: .sofa, transform: .translationAndYaw(x: 2.5, y: 0.4, z: -3.2, yawRadians: 0), dimensions: ScanPoint3D(x: 2.0, y: 0.8, z: 0.9)),
                RawCapturedObject(category: .table, transform: .translationAndYaw(x: 2.5, y: 0.4, z: -1.8, yawRadians: 0), dimensions: ScanPoint3D(x: 1.2, y: 0.75, z: 0.7))
            ]
        )

        let graph = RoomPlanConverter.convert(structure: scan)

        XCTAssertEqual(graph.rooms.count, 1, "Noisy scan must close into 1 exact room")
        let room = try XCTUnwrap(graph.rooms.values.first)
        XCTAssertEqual(room.area, 20.0, accuracy: 0.35)

        // All 4 walls should be strictly orthogonal after Manhattan alignment (angle diff ~0 or ~90 deg).
        for wall in graph.walls.values {
            let dir = graph.wallDirection(wall.id)
            let aligned = abs(dir.x) < 0.02 || abs(dir.y) < 0.02
            XCTAssertTrue(aligned, "Wall direction \(dir) should be Manhattan-aligned")
        }

        // Openings mapped with accurate sill heights.
        XCTAssertEqual(graph.openings.count, 2)
        let door = try XCTUnwrap(graph.openings.values.first { $0.kind == .singleDoor })
        let window = try XCTUnwrap(graph.openings.values.first { $0.kind == .window })
        XCTAssertEqual(door.sillHeight, 0.0, accuracy: 0.05)
        XCTAssertEqual(window.sillHeight, 0.90, accuracy: 0.05)

        // Furniture objects mapped to symbols.
        XCTAssertEqual(graph.symbols.count, 2)
        XCTAssertTrue(graph.symbols.values.contains { $0.kind == .sofa })
        XCTAssertTrue(graph.symbols.values.contains { $0.kind == .table })
    }

    func testMultiRoomApartmentMergesAdjacentParallelWallsIntoSinglePartition() {
        let demo = SampleScanFactory.makeDemoTwoRoomApartment()
        let graph = RoomPlanConverter.convert(structure: demo)

        // 2 rooms sharing 1 merged partition wall -> 7 walls total (or 7 after T-splits at top/bottom), 2 closed rooms!
        XCTAssertEqual(graph.rooms.count, 2, "Demo two-room apartment must produce 2 closed rooms")
        XCTAssertEqual(graph.openings.count, 4, "All 2 doors and 2 windows must attach to walls")
        XCTAssertEqual(graph.symbols.count, 3, "Sofa, table, and bed must map to symbols")

        // Verify the merged partition wall has thickness >= 0.16 m (computed from 18 cm separation).
        let partitionWalls = graph.walls.values.filter { w in
            guard let (a, b) = graph.wallEndpoints(w.id) else { return false }
            let midX = (a.x + b.x) * 0.5
            return abs(midX - 5.09) < 0.15 && abs(a.x - b.x) < 0.05
        }
        XCTAssertEqual(partitionWalls.count, 1, "Two parallel adjacent room walls must merge into 1 partition wall")
        if let partition = partitionWalls.first {
            XCTAssertGreaterThanOrEqual(partition.thickness, 0.16)
        }

        // Combined area ~ (5.09 * 4) + (3.59 * 4) = 34.72 m^2
        let totalArea = graph.rooms.values.reduce(0.0) { $0 + $1.area }
        XCTAssertEqual(totalArea, 34.72, accuracy: 0.6)
    }
}

import XCTest
@testable import CADCore

final class QuadtreeAndSnapEngineTests: XCTestCase {
    private let eps = 1e-6

    func testQuadtreeSubdivisionQueryNearestAndRemove() throws {
        let tree = Quadtree<Int>(
            bounds: Rect2D(minX: 0, minY: 0, maxX: 100, maxY: 100),
            capacity: 4,
            maxDepth: 6
        )

        var points: [Int: Vec2] = [:]
        var id = 0
        for x in stride(from: 5.0, through: 95.0, by: 10.0) {
            for y in stride(from: 5.0, through: 95.0, by: 10.0) {
                let p = Vec2(x, y)
                points[id] = p
                tree.insert(id, bounds: Rect2D(point: p, radius: 0.5))
                id += 1
            }
        }

        // Query a 12x12 region around (25, 25): should contain only (25, 25).
        let hits = tree.query(in: Rect2D(minX: 20, minY: 20, maxX: 30, maxY: 30))
        XCTAssertEqual(hits.count, 1)
        let hitID = try XCTUnwrap(hits.first)
        XCTAssertEqual(points[hitID], Vec2(25, 25))

        // Nearest point to (26.2, 24.5) should be (25, 25).
        let nearest = try XCTUnwrap(
            tree.nearest(to: Vec2(26.2, 24.5), maxDistance: 5.0) { elem, pt in
                points[elem]!.distance(to: pt)
            }
        )
        XCTAssertEqual(nearest.element, hitID)
        XCTAssertEqual(nearest.distance, Vec2(25, 25).distance(to: Vec2(26.2, 24.5)), accuracy: eps)

        // Remove and confirm query returns empty.
        XCTAssertTrue(tree.remove(hitID))
        XCTAssertTrue(tree.query(in: Rect2D(minX: 20, minY: 20, maxX: 30, maxY: 30)).isEmpty)
    }

    func testSnapEnginePriorityEndpointMidpointPerpendicularExtensionAngleGrid() {
        var graph = CADGraph()
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(4, 0))
        _ = graph.addWall(from: Vec2(6, 2), to: Vec2(6, 5))
        let index = CADSpatialIndex(graph: graph)
        let opts = SnapOptions(snapRadius: 0.25, angleLockIncrementDegrees: 15.0, gridSpacing: 0.10)

        // 1. Endpoint snap near (4, 0)
        let endpoint = SnapEngine.snap(rawPoint: Vec2(4.08, 0.06), in: graph, spatialIndex: index, options: opts)
        XCTAssertEqual(endpoint.kind, .endpoint)
        XCTAssertEqual(endpoint.point.x, 4.0, accuracy: eps)
        XCTAssertEqual(endpoint.point.y, 0.0, accuracy: eps)

        // 2. Intersection snap of wall extensions at (6, 0)
        let intersection = SnapEngine.snap(rawPoint: Vec2(5.95, 0.08), in: graph, spatialIndex: index, options: opts)
        XCTAssertEqual(intersection.kind, .intersection)
        XCTAssertEqual(intersection.point.x, 6.0, accuracy: eps)
        XCTAssertEqual(intersection.point.y, 0.0, accuracy: eps)
        XCTAssertEqual(intersection.guideLines.count, 2)

        // 3. Midpoint snap near (2, 0)
        let midpoint = SnapEngine.snap(rawPoint: Vec2(2.05, 0.07), in: graph, spatialIndex: index, options: opts)
        XCTAssertEqual(midpoint.kind, .midpoint)
        XCTAssertEqual(midpoint.point.x, 2.0, accuracy: eps)
        XCTAssertEqual(midpoint.point.y, 0.0, accuracy: eps)

        // 4. Perpendicular snap from anchor (1.2, 3.0) onto horizontal wall at (1.2, 0.0)
        let perp = SnapEngine.snap(
            rawPoint: Vec2(1.25, 0.08),
            anchorPoint: Vec2(1.2, 3.0),
            in: graph,
            spatialIndex: index,
            options: opts
        )
        XCTAssertEqual(perp.kind, .perpendicular)
        XCTAssertEqual(perp.point.x, 1.2, accuracy: eps)
        XCTAssertEqual(perp.point.y, 0.0, accuracy: eps)

        // 5. Extension line snap past end of horizontal wall at (5.0, 0.0)
        let ext = SnapEngine.snap(rawPoint: Vec2(5.0, 0.08), in: graph, spatialIndex: index, options: opts)
        XCTAssertEqual(ext.kind, .extensionLine)
        XCTAssertEqual(ext.point.x, 5.0, accuracy: eps)
        XCTAssertEqual(ext.point.y, 0.0, accuracy: eps)

        // 6. Angle lock (45 deg) from anchor (10, 10)
        let slightlyOff45 = Vec2(10 + cos(46.5 * .pi / 180.0) * 2.0, 10 + sin(46.5 * .pi / 180.0) * 2.0)
        let angleSnap = SnapEngine.snap(
            rawPoint: slightlyOff45,
            anchorPoint: Vec2(10, 10),
            in: graph,
            spatialIndex: index,
            options: opts
        )
        XCTAssertEqual(angleSnap.kind, .angleLock)
        let lockedAngle = (angleSnap.point - Vec2(10, 10)).angle * 180.0 / .pi
        XCTAssertEqual(lockedAngle, 45.0, accuracy: 1e-5)

        // 7. Grid snap fallback in open space without anchor
        let gridSnap = SnapEngine.snap(rawPoint: Vec2(12.34, 15.67), in: graph, spatialIndex: index, options: opts)
        XCTAssertEqual(gridSnap.kind, .grid)
        XCTAssertEqual(gridSnap.point.x, 12.3, accuracy: eps)
        XCTAssertEqual(gridSnap.point.y, 15.7, accuracy: eps)
    }

    func testSpatialIndexHitTestPrioritizesVertexOverWall() {
        var graph = CADGraph()
        let wall = graph.addWall(from: Vec2(0, 0), to: Vec2(4, 0))[0]
        let index = CADSpatialIndex(graph: graph)

        let hitVertex = index.hitTest(at: Vec2(0.03, 0.02), radius: 0.2, in: graph)
        XCTAssertEqual(hitVertex, .vertex(wall.startVertexID))

        let hitWall = index.hitTest(at: Vec2(2.0, 0.05), radius: 0.2, in: graph)
        XCTAssertEqual(hitWall, .wall(wall.id))
    }
}

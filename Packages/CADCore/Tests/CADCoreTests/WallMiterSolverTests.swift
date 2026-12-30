import XCTest
@testable import CADCore

final class WallMiterSolverTests: XCTestCase {
    private let eps = 1e-6

    private func totalTriangleArea(_ triangles: [(Vec2, Vec2, Vec2)]) -> Double {
        triangles.reduce(0.0) { acc, tri in
            acc + 0.5 * abs((tri.1 - tri.0).cross(tri.2 - tri.0))
        }
    }

    func testLCornerMiterMatchesExactInnerAndOuterCorners() throws {
        var graph = CADGraph()
        let w1 = graph.addWall(from: Vec2(0, 0), to: Vec2(4, 0), thickness: 0.20)[0]
        let w2 = graph.addWall(from: Vec2(0, 0), to: Vec2(0, 3), thickness: 0.20)[0]

        let solved = WallMiterSolver.solve(graph: graph)
        let g1 = try XCTUnwrap(solved[w1.id])
        let g2 = try XCTUnwrap(solved[w2.id])

        // At (0, 0), wall 1 (+X) and wall 2 (+Y) meet with thickness 0.20 (half = 0.10).
        // Inner corner is (0.10, 0.10), outer corner is (-0.10, -0.10).
        XCTAssertEqual(g1.startLeft.x, 0.10, accuracy: eps)
        XCTAssertEqual(g1.startLeft.y, 0.10, accuracy: eps)
        XCTAssertEqual(g1.startRight.x, -0.10, accuracy: eps)
        XCTAssertEqual(g1.startRight.y, -0.10, accuracy: eps)

        // Shared miter points match identically on wall 2.
        XCTAssertEqual(g2.startRight.x, 0.10, accuracy: eps)
        XCTAssertEqual(g2.startRight.y, 0.10, accuracy: eps)
        XCTAssertEqual(g2.startLeft.x, -0.10, accuracy: eps)
        XCTAssertEqual(g2.startLeft.y, -0.10, accuracy: eps)

        // Exact combined L-wall area: 4*0.2 + 3*0.2 = 1.40 m^2 (miter adds/removes equal triangles).
        let combinedArea = totalTriangleArea(g1.triangles) + totalTriangleArea(g2.triangles)
        XCTAssertEqual(combinedArea, 1.40, accuracy: 1e-4)
    }

    func testTJunctionCleanFlushConnectionZeroOverlap() throws {
        var graph = CADGraph()
        // Horizontal wall from (-4, 0) to (4, 0), then vertical stem from (0, 0) to (0, 3).
        _ = graph.addWall(from: Vec2(-4, 0), to: Vec2(4, 0), thickness: 0.20)
        let stemWalls = graph.addWall(from: Vec2(0, 0), to: Vec2(0, 3), thickness: 0.20)
        XCTAssertEqual(graph.walls.count, 3, "T-junction must split horizontal wall into 2 segments + 1 stem")

        let stemID = try XCTUnwrap(stemWalls.first?.id)
        let solved = WallMiterSolver.solve(graph: graph)
        XCTAssertEqual(solved.count, 3)

        let stemGeom = try XCTUnwrap(solved[stemID])
        // Stem startRight meets East wall left edge at (+0.10, +0.10), startLeft meets West wall right edge at (-0.10, +0.10).
        XCTAssertEqual(stemGeom.startRight.x, 0.10, accuracy: eps)
        XCTAssertEqual(stemGeom.startRight.y, 0.10, accuracy: eps)
        XCTAssertEqual(stemGeom.startLeft.x, -0.10, accuracy: eps)
        XCTAssertEqual(stemGeom.startLeft.y, 0.10, accuracy: eps)

        // Exact union area of 8m x 0.2m horizontal wall + (3.0 - 0.1)m x 0.2m stem = 1.60 + 0.58 = 2.18 m^2.
        let totalArea = solved.values.reduce(0.0) { $0 + totalTriangleArea($1.triangles) }
        XCTAssertEqual(totalArea, 2.18, accuracy: 1e-4)
    }

    func testXCrossingExactAreaPartition() {
        var graph = CADGraph()
        _ = graph.addWall(from: Vec2(-3, 0), to: Vec2(3, 0), thickness: 0.20)
        _ = graph.addWall(from: Vec2(0, -2), to: Vec2(0, 2), thickness: 0.20)

        XCTAssertEqual(graph.walls.count, 4, "X-crossing must split both walls into 4 segments")

        let solved = WallMiterSolver.solve(graph: graph)
        // Exact union area = 6*0.2 + 4*0.2 - 0.2*0.2 = 1.2 + 0.8 - 0.04 = 1.96 m^2.
        let totalArea = solved.values.reduce(0.0) { $0 + totalTriangleArea($1.triangles) }
        XCTAssertEqual(totalArea, 1.96, accuracy: 1e-4)
    }

    func testAcuteAngleMiterLimitClampsSpikes() throws {
        var graph = CADGraph()
        let w1 = graph.addWall(from: Vec2(0, 0), to: Vec2(5, 0), thickness: 0.20)[0]
        let angleRad = 8.0 * .pi / 180.0
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(cos(angleRad) * 5, sin(angleRad) * 5), thickness: 0.20)

        let solved = WallMiterSolver.solve(graph: graph, miterLimit: 2.5)
        let g1 = try XCTUnwrap(solved[w1.id])

        // Max distance from vertex (0,0) must not exceed halfThickness * miterLimit = 0.25 m.
        XCTAssertLessThanOrEqual(g1.startLeft.distance(to: .zero), 0.25 + eps)
        XCTAssertLessThanOrEqual(g1.startRight.distance(to: .zero), 0.25 + eps)
    }

    func testOpeningCutoutSplitsWallPolygons() throws {
        var graph = CADGraph()
        let wall = graph.addWall(from: Vec2(0, 0), to: Vec2(5, 0), thickness: 0.20)[0]
        let door = Opening(wallID: wall.id, kind: .singleDoor, offsetFromStart: 2.5, width: 1.0, height: 2.05)
        graph.openings[door.id] = door

        let solved = WallMiterSolver.solve(graph: graph)
        let geom = try XCTUnwrap(solved[wall.id])

        XCTAssertEqual(geom.solidPolygons.count, 2)
        // Net area = (5.0 - 1.0) * 0.20 = 0.80 m^2.
        XCTAssertEqual(totalTriangleArea(geom.triangles), 0.80, accuracy: 1e-4)
    }
}

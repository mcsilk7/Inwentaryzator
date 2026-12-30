import XCTest
@testable import CADCore
@testable import CADRenderer

final class CADRendererTests: XCTestCase {
    private let eps = 1e-6

    func testCamera2DWorldScreenRoundTripAndZoomAroundFocalPoint() {
        var cam = Camera2D(center: Vec2(2.0, 3.0), pointsPerMeter: 100.0, viewportSize: Vec2(1000, 800))

        let worldPt = Vec2(4.25, -1.75)
        let screenPt = cam.worldToScreen(worldPt)
        let back = cam.screenToWorld(screenPt)
        XCTAssertEqual(back.x, worldPt.x, accuracy: eps)
        XCTAssertEqual(back.y, worldPt.y, accuracy: eps)

        // Zooming 2.5x around `focalScreen` must keep the world point under `focalScreen` fixed.
        let focalScreen = Vec2(720, 260)
        let worldBefore = cam.screenToWorld(focalScreen)
        cam.zoom(by: 2.5, aroundScreenPoint: focalScreen)
        let worldAfter = cam.screenToWorld(focalScreen)
        XCTAssertEqual(worldBefore.x, worldAfter.x, accuracy: eps)
        XCTAssertEqual(worldBefore.y, worldAfter.y, accuracy: eps)

        // Panning by screen delta shifts screen projection of any world point by that exact delta.
        let pScreenBefore = cam.worldToScreen(worldPt)
        cam.pan(byScreenDelta: Vec2(45, -30))
        let pScreenAfter = cam.worldToScreen(worldPt)
        XCTAssertEqual(pScreenAfter.x - pScreenBefore.x, 45.0, accuracy: eps)
        XCTAssertEqual(pScreenAfter.y - pScreenBefore.y, -30.0, accuracy: eps)
    }

    func testDimensionLayoutAvoidsLabelCollisions() {
        var graph = CADGraph()
        // Create two very close parallel short walls so their initial labels would collide without resolution.
        _ = graph.addWall(from: Vec2(0, 0), to: Vec2(1.0, 0))
        _ = graph.addWall(from: Vec2(0, 0.05), to: Vec2(1.0, 0.05))
        let cam = Camera2D(center: Vec2(0.5, 0.025), pointsPerMeter: 80.0, viewportSize: Vec2(800, 600))

        let dims = DimensionLayoutSolver.layout(graph: graph, camera: cam)
        XCTAssertEqual(dims.count, 2)

        let p0 = cam.worldToScreen(dims[0].labelPosition)
        let p1 = cam.worldToScreen(dims[1].labelPosition)
        XCTAssertGreaterThan(p0.distance(to: p1), 15.0, "Collision solver must separate overlapping labels")
    }

    func testMeshBuilderProducesFillLineAndLabelBuffers() {
        var graph = CADGraph()
        let w = graph.addWall(from: Vec2(0, 0), to: Vec2(5, 0))[0]
        _ = graph.addWall(from: Vec2(5, 0), to: Vec2(5, 4))
        _ = graph.addWall(from: Vec2(5, 4), to: Vec2(0, 4))
        _ = graph.addWall(from: Vec2(0, 4), to: Vec2(0, 0))
        graph.openings[UUID()] = Opening(wallID: w.id, kind: .singleDoor, offsetFromStart: 2.0, width: 0.9, height: 2.05)
        graph.symbols[UUID()] = Symbol(kind: .powerOutlet, position: Vec2(1.0, 0.3), label: "230V")
        graph.rebuildRooms()

        let cam = Camera2D(center: Vec2(2.5, 2.0), pointsPerMeter: 80.0, viewportSize: Vec2(800, 600))
        let preview = DrawingPreviewState(
            startPoint: Vec2(0, 0),
            currentSnap: SnapResult(point: Vec2(2, 2), kind: .angleLock)
        )
        let batch = MeshBuilder.build(graph: graph, camera: cam, preview: preview)

        XCTAssertGreaterThan(batch.fillVertices.count, 0)
        XCTAssertEqual(batch.fillVertices.count % 3, 0, "Fill buffer must consist of complete triangles")
        XCTAssertGreaterThan(batch.lineVertices.count, 0)
        XCTAssertEqual(batch.lineVertices.count % 6, 0, "AA line buffer must consist of complete 6-vertex quads")
        XCTAssertTrue(batch.labels.contains { $0.text.contains("20.00") })
    }
}

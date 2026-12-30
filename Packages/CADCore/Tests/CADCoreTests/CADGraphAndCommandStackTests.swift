import XCTest
@testable import CADCore

final class CADGraphAndCommandStackTests: XCTestCase {
    private let eps = 1e-5

    func testFullUndoRedoReversibilityAcrossWallsSplitsOpeningsAndSymbols() throws {
        var graph = CADGraph()
        var stack = CommandStack()

        let emptySnapshot = graph

        // 1. Build a 5m x 4m room via compound command.
        let buildRect = CADCommand.compound(
            name: "Create Rectangle Room",
            commands: [
                .addWall(start: Vec2(0, 0), end: Vec2(5, 0), thickness: 0.15, height: 2.65, isLoadBearing: true, layerID: Layer.defaultWallsID, materialName: "Brick"),
                .addWall(start: Vec2(5, 0), end: Vec2(5, 4), thickness: 0.15, height: 2.65, isLoadBearing: true, layerID: Layer.defaultWallsID, materialName: "Brick"),
                .addWall(start: Vec2(5, 4), end: Vec2(0, 4), thickness: 0.15, height: 2.65, isLoadBearing: true, layerID: Layer.defaultWallsID, materialName: "Brick"),
                .addWall(start: Vec2(0, 4), end: Vec2(0, 0), thickness: 0.15, height: 2.65, isLoadBearing: true, layerID: Layer.defaultWallsID, materialName: "Brick")
            ]
        )
        stack.execute(buildRect, on: &graph)
        XCTAssertEqual(graph.rooms.count, 1)
        XCTAssertEqual(try XCTUnwrap(graph.rooms.values.first?.area), 20.0, accuracy: eps)

        // 2. Add a door on bottom wall.
        let bottomWall = try XCTUnwrap(graph.walls.values.first { w in
            let (a, b) = graph.wallEndpoints(w.id)!
            return abs(a.y) < eps && abs(b.y) < eps
        })
        let door = Opening(wallID: bottomWall.id, kind: .singleDoor, offsetFromStart: 1.5, width: 0.9, height: 2.05)
        stack.execute(.addOpening(door), on: &graph)
        XCTAssertEqual(graph.openings.count, 1)

        // 3. Add interior partition wall splitting bottom & top walls (T-junction) -> 2 rooms!
        stack.execute(
            .addWall(start: Vec2(3, 0), end: Vec2(3, 4), thickness: 0.12, height: 2.65, isLoadBearing: false, layerID: Layer.defaultWallsID, materialName: "Drywall"),
            on: &graph
        )
        XCTAssertEqual(graph.rooms.count, 2)
        XCTAssertEqual(graph.openings.count, 1, "Opening must migrate cleanly across wall split")

        // 4. Add electrical symbol and move a corner vertex.
        let outlet = Symbol(kind: .powerOutlet, position: Vec2(0.5, 0.2))
        stack.execute(.addSymbol(outlet), on: &graph)

        let corner54 = try XCTUnwrap(graph.vertices.values.first { $0.position.distance(to: Vec2(5, 4)) < eps })
        stack.execute(.moveVertex(vertexID: corner54.id, from: corner54.position, to: Vec2(6, 4)), on: &graph)

        let finalSnapshot = graph
        XCTAssertEqual(stack.undoCount, 5)
        XCTAssertFalse(stack.canRedo)

        // Undo all 5 commands step by step -> must exactly restore empty graph.
        for _ in 0..<5 {
            XCTAssertTrue(stack.undo(on: &graph))
        }
        XCTAssertEqual(graph, emptySnapshot)
        XCTAssertFalse(stack.canUndo)
        XCTAssertEqual(stack.redoCount, 5)

        // Redo all 5 commands -> must exactly match finalSnapshot.
        for _ in 0..<5 {
            XCTAssertTrue(stack.redo(on: &graph))
        }
        XCTAssertEqual(graph, finalSnapshot)
    }

    func testTakeoffEngineAndDocumentCodableRoundTrip() throws {
        var graph = CADGraph()
        var stack = CommandStack()

        stack.execute(
            .compound(name: "Room", commands: [
                .addWall(start: Vec2(0, 0), end: Vec2(4, 0), thickness: 0.15, height: 2.5, isLoadBearing: false, layerID: Layer.defaultWallsID, materialName: "Drywall"),
                .addWall(start: Vec2(4, 0), end: Vec2(4, 3), thickness: 0.15, height: 2.5, isLoadBearing: false, layerID: Layer.defaultWallsID, materialName: "Drywall"),
                .addWall(start: Vec2(4, 3), end: Vec2(0, 3), thickness: 0.15, height: 2.5, isLoadBearing: false, layerID: Layer.defaultWallsID, materialName: "Drywall"),
                .addWall(start: Vec2(0, 3), end: Vec2(0, 0), thickness: 0.15, height: 2.5, isLoadBearing: false, layerID: Layer.defaultWallsID, materialName: "Drywall")
            ]),
            on: &graph
        )
        stack.execute(.addSymbol(Symbol(kind: .powerOutlet, position: Vec2(1, 0.2))), on: &graph)
        stack.execute(.addSymbol(Symbol(kind: .powerOutlet, position: Vec2(2, 0.2))), on: &graph)

        let takeoff = TakeoffEngine.calculate(graph: graph)
        XCTAssertEqual(takeoff.totalFloorAreaSqM, 12.0, accuracy: eps)
        XCTAssertEqual(takeoff.totalWallLengthMeters, 14.0, accuracy: eps)
        XCTAssertGreaterThan(takeoff.grandTotalCost, 0)

        let doc = CADDocument(name: "Apartment 12", graph: graph)
        let jsonData = try doc.encodeJSON()
        let decoded = try CADDocument.decodeJSON(from: jsonData)
        XCTAssertEqual(decoded.id, doc.id)
        XCTAssertEqual(decoded.name, doc.name)
        XCTAssertEqual(decoded.graph, doc.graph)

        // CommandStack itself must also be Codable.
        let stackData = try JSONEncoder().encode(stack)
        let decodedStack = try JSONDecoder().decode(CommandStack.self, from: stackData)
        XCTAssertEqual(decodedStack.undoCount, stack.undoCount)
    }
}

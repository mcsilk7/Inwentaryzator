import XCTest
@testable import CADCore
@testable import CADExport

final class CADExportTests: XCTestCase {
    private func makeSampleDocument() -> CADDocument {
        var graph = CADGraph()
        let wSouth = graph.addWall(from: Vec2(0, 0), to: Vec2(5, 0), thickness: 0.20, height: 2.65)[0]
        let wEast = graph.addWall(from: Vec2(5, 0), to: Vec2(5, 4), thickness: 0.20, height: 2.65)[0]
        _ = graph.addWall(from: Vec2(5, 4), to: Vec2(0, 4), thickness: 0.20, height: 2.65)
        _ = graph.addWall(from: Vec2(0, 4), to: Vec2(0, 0), thickness: 0.20, height: 2.65)
        graph.rebuildRooms()

        let door = Opening(wallID: wSouth.id, kind: .singleDoor, offsetFromStart: 1.5, width: 0.9, height: 2.05)
        let window = Opening(wallID: wEast.id, kind: .window, offsetFromStart: 2.0, width: 1.5, height: 1.4, sillHeight: 0.85)
        graph.openings[door.id] = door
        graph.openings[window.id] = window

        let outlet = Symbol(kind: .powerOutlet, position: Vec2(0.8, 0.3))
        let sofa = Symbol(kind: .sofa, position: Vec2(2.5, 3.0))
        graph.symbols[outlet.id] = outlet
        graph.symbols[sofa.id] = sofa

        return CADDocument(name: "Apartament, 12A", graph: graph)
    }

    func testDXFExporterGeneratesValidASCIISectionsBlocksAndEntities() {
        let doc = makeSampleDocument()
        let dxf = DXFExporter.export(graph: doc.graph, options: .init(unitSystem: .millimeters))
        let lines = dxf.split(separator: "\n", omittingEmptySubsequences: false).dropLast()

        // Every DXF group code must be paired with a value -> even number of lines.
        XCTAssertEqual(lines.count % 2, 0, "DXF must consist of exact (groupCode, value) pairs")
        XCTAssertTrue(dxf.hasPrefix("0\nSECTION\n2\nHEADER\n"))
        XCTAssertTrue(dxf.contains("AC1015"))
        XCTAssertTrue(dxf.contains("$INSUNITS\n70\n4\n"))
        XCTAssertTrue(dxf.contains("0\nSECTION\n2\nTABLES\n"))
        XCTAssertTrue(dxf.contains("0\nSECTION\n2\nBLOCKS\n"))
        XCTAssertTrue(dxf.contains("2\nSYM_POWEROUTLET\n"))
        XCTAssertTrue(dxf.contains("2\nSYM_SOFA\n"))
        XCTAssertTrue(dxf.contains("0\nSECTION\n2\nENTITIES\n"))
        XCTAssertTrue(dxf.contains("0\nLWPOLYLINE\n"))
        XCTAssertTrue(dxf.contains("0\nLINE\n"))
        XCTAssertTrue(dxf.contains("0\nARC\n"))
        XCTAssertTrue(dxf.contains("0\nINSERT\n"))
        XCTAssertTrue(dxf.contains("0\nMTEXT\n"))
        XCTAssertTrue(dxf.contains("0\nDIMENSION\n"))
        XCTAssertTrue(dxf.hasSuffix("0\nENDSEC\n0\nEOF\n"))

        // Balanced SECTION / ENDSEC counts (4 sections: HEADER, TABLES, BLOCKS, ENTITIES).
        let sectionCount = lines.enumerated().filter { $0.offset % 2 == 1 && $0.element == "SECTION" }.count
        let endsecCount = lines.enumerated().filter { $0.offset % 2 == 1 && $0.element == "ENDSEC" }.count
        XCTAssertEqual(sectionCount, 4)
        XCTAssertEqual(endsecCount, 4)
    }

    func testBOMExporterCSVFormattingAndEscaping() {
        let doc = makeSampleDocument()
        let summary = TakeoffEngine.calculate(graph: doc.graph, catalog: doc.pricingCatalog)
        let csv = BOMExporter.exportCSV(summary: summary, projectName: doc.name)

        XCTAssertTrue(csv.hasPrefix("Category,Item,Quantity,Unit,Unit Price,Total Price,Currency\r\n"))
        XCTAssertTrue(csv.contains("\"Apartament, 12A\""), "Project name with comma must be RFC 4180 CSV-quoted")
        XCTAssertTrue(csv.contains("Total Floor Area,20.00,m2"))
        XCTAssertTrue(csv.contains("Grand Total Cost"))
    }

    func testProjectBundleStoreRoundTripWithHistoryAndPhotos() throws {
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("InwentaryzatorStoreTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = ProjectBundleStore(rootDirectory: tempRoot)
        var doc = makeSampleDocument()
        var stack = CommandStack()
        stack.execute(.addSymbol(Symbol(kind: .lightSwitch, position: Vec2(0.3, 1.0))), on: &doc.graph)

        try store.save(document: doc, commandStack: stack)
        let photoBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02])
        let photoFile = try store.savePhoto(data: photoBytes, filename: "corner_1.jpg", forProjectID: doc.id)

        let listed = store.listProjects()
        XCTAssertEqual(listed.count, 1)
        XCTAssertEqual(listed[0].id, doc.id)
        XCTAssertEqual(listed[0].roomCount, 1)
        XCTAssertEqual(listed[0].totalAreaSqM, 20.0, accuracy: 1e-4)

        let loaded = try store.load(id: doc.id)
        XCTAssertEqual(loaded.document.graph, doc.graph)
        XCTAssertEqual(loaded.commandStack.undoCount, 1)

        let loadedPhoto = try store.loadPhoto(filename: photoFile, forProjectID: doc.id)
        XCTAssertEqual(loadedPhoto, photoBytes)

        try store.delete(id: doc.id)
        XCTAssertTrue(store.listProjects().isEmpty)
    }

    func testMesh3DExtruderGeneratesWatertightFloorAndWallCutouts() {
        let doc = makeSampleDocument()
        let model = Mesh3DExtruder.extrude(graph: doc.graph)

        // Floor has 2 triangles (6 indices) for 5x4 rectangular room.
        XCTAssertEqual(model.floorMesh.indices.count, 6)
        XCTAssertEqual(model.floorMesh.positions.count, model.floorMesh.normals.count)

        // Walls: 4 walls + door lintel + window sill + window lintel -> multiple extruded 6-face boxes (36 indices each).
        // South wall (2 piers + 1 door lintel = 3 boxes), East wall (2 piers + 1 sill + 1 lintel = 4 boxes),
        // North wall (1 box), West wall (1 box) -> 9 boxes * 36 indices = 324 indices!
        XCTAssertEqual(model.wallMesh.indices.count, 9 * 36)
        XCTAssertEqual(model.wallMesh.positions.count, model.wallMesh.normals.count)

        for idx in model.wallMesh.indices {
            XCTAssertLessThan(Int(idx), model.wallMesh.positions.count)
        }
    }
}

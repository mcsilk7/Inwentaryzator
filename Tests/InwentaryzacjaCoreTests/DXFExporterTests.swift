import Foundation
import Testing
@testable import InwentaryzacjaCore

@Suite("DXFExporter")
struct DXFExporterTests {
    private let tolerance = 1e-6

    @Test("Wall splitting around openings produces exact solid intervals")
    func solidWallIntervals() {
        let door = Opening(kind: .door, offsetFromStart: 1.5, width: 1.0, height: 2.0)
        let window = Opening(kind: .window, offsetFromStart: 3.5, width: 1.0, height: 1.2, sillHeight: 0.9)

        let intervals = DXFExporter.solidWallIntervals(wallLength: 5.0, openings: [window, door])

        #expect(intervals.count == 3)
        #expect(abs(intervals[0].0 - 0.0) < tolerance && abs(intervals[0].1 - 1.0) < tolerance)
        #expect(abs(intervals[1].0 - 2.0) < tolerance && abs(intervals[1].1 - 3.0) < tolerance)
        #expect(abs(intervals[2].0 - 4.0) < tolerance && abs(intervals[2].1 - 5.0) < tolerance)
    }

    @Test("DXF export produces valid R12 structure with layers, entities, dimensions, and area")
    func exportValidDXF() {
        let door = Opening(kind: .door, offsetFromStart: 2.0, width: 0.9, height: 2.05)
        let window = Opening(kind: .window, offsetFromStart: 2.0, width: 1.4, height: 1.3, sillHeight: 0.9)

        let room = Room(
            name: "Living Room",
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 5, y: 0), openings: [door]),
                Wall(start: Point2D(x: 5, y: 0), end: Point2D(x: 5, y: 4), openings: [window]),
                Wall(start: Point2D(x: 5, y: 4), end: Point2D(x: 0, y: 4)),
                Wall(start: Point2D(x: 0, y: 4), end: Point2D(x: 0, y: 0))
            ]
        )

        let dxf = DXFExporter.export(room: room)

        #expect(dxf.hasPrefix("0\nSECTION\n2\nHEADER\n"))
        #expect(dxf.contains("AC1009"))
        #expect(dxf.contains("$INSUNITS\n70\n6\n"))
        #expect(dxf.contains("2\nWALLS\n"))
        #expect(dxf.contains("2\nDOORS\n"))
        #expect(dxf.contains("2\nWINDOWS\n"))
        #expect(dxf.contains("2\nDIMENSIONS\n"))
        #expect(dxf.contains("2\nLABELS\n"))
        #expect(dxf.contains("0\nARC\n8\nDOORS\n"))
        #expect(dxf.contains("1\n5.00 m\n"))
        #expect(dxf.contains("1\nLiving Room\n"))
        #expect(dxf.contains("1\n20.00 m2\n"))
        #expect(dxf.hasSuffix("0\nENDSEC\n0\nEOF\n"))

        let data = DXFExporter.exportData(room: room)
        #expect(!data.isEmpty)
    }

    @Test("DXF export scales coordinates and labels for millimeters")
    func exportMillimeters() {
        let room = Room(
            name: "Bath",
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 2.5, y: 0))
            ]
        )

        let dxf = DXFExporter.export(
            room: room,
            options: DXFExporter.Options(unit: .millimeters)
        )

        #expect(dxf.contains("$INSUNITS\n70\n4\n"))
        #expect(dxf.contains("11\n2500.0000\n"))
        #expect(dxf.contains("1\n2500 mm\n"))
    }
}

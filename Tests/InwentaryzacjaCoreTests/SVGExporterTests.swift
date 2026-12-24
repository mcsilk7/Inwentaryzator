import Foundation
import Testing
@testable import InwentaryzacjaCore

@Suite("SVGExporter")
struct SVGExporterTests {
    @Test("SVG export renders floor polygon, walls, door swing arc, windows, and labels")
    func exportCompleteRoom() {
        let door = Opening(kind: .door, offsetFromStart: 1.5, width: 0.9, height: 2.05)
        let window = Opening(kind: .window, offsetFromStart: 2.0, width: 1.4, height: 1.3, sillHeight: 0.9)

        let room = Room(
            name: "Kitchen & Dining",
            walls: [
                Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 5, y: 0), openings: [door]),
                Wall(start: Point2D(x: 5, y: 0), end: Point2D(x: 5, y: 4), openings: [window]),
                Wall(start: Point2D(x: 5, y: 4), end: Point2D(x: 0, y: 4)),
                Wall(start: Point2D(x: 0, y: 4), end: Point2D(x: 0, y: 0))
            ]
        )

        let svg = SVGExporter.export(room: room)

        #expect(svg.hasPrefix("<svg "))
        #expect(svg.hasSuffix("</svg>\n"))
        #expect(svg.contains("id=\"grid\""))
        #expect(svg.contains("id=\"floor\""))
        #expect(svg.contains("id=\"walls\""))
        #expect(svg.contains("id=\"openings\""))
        #expect(svg.contains("<path d=\"M ")) // door swing arc
        #expect(svg.contains("#2563eb")) // window stroke
        #expect(svg.contains("5.00 m"))
        #expect(svg.contains("Kitchen &amp; Dining")) // XML escaped
        #expect(svg.contains("20.00 m²"))

        let data = SVGExporter.exportData(room: room)
        #expect(!data.isEmpty)
    }

    @Test("SVG export handles empty room gracefully")
    func exportEmptyRoom() {
        let svg = SVGExporter.export(room: Room(name: "Empty"))

        #expect(svg.contains("<svg "))
        #expect(svg.contains("Empty Room"))
        #expect(svg.contains("</svg>"))
    }
}

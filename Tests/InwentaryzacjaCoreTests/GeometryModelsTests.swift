import Foundation
import Testing
@testable import InwentaryzacjaCore

@Suite("Geometry Models")
struct GeometryModelsTests {
    private let tolerance = 1e-9

    @Test("Point2D distance calculation")
    func pointDistance() {
        let a = Point2D(x: 1.0, y: 2.0)
        let b = Point2D(x: 4.0, y: 6.0)

        #expect(abs(a.distance(to: b) - 5.0) < tolerance)
        #expect(abs(a.distance(to: a) - 0.0) < tolerance)
    }

    @Test("Point2D midpoint calculation")
    func pointMidpoint() {
        let a = Point2D(x: -2.0, y: 4.0)
        let b = Point2D(x: 6.0, y: -2.0)
        let mid = a.midpoint(to: b)

        #expect(abs(mid.x - 2.0) < tolerance)
        #expect(abs(mid.y - 1.0) < tolerance)
    }

    @Test("Wall length and midpoint")
    func wallLengthAndMidpoint() {
        let wall = Wall(
            start: Point2D(x: 0.0, y: 0.0),
            end: Point2D(x: 3.0, y: 4.0)
        )

        #expect(abs(wall.length - 5.0) < tolerance)
        #expect(abs(wall.midpoint.x - 1.5) < tolerance)
        #expect(abs(wall.midpoint.y - 2.0) < tolerance)
    }

    @Test("Wall angle in all cardinal and diagonal directions")
    func wallAngles() {
        let east = Wall(start: .zero, end: Point2D(x: 2.0, y: 0.0))
        let north = Wall(start: .zero, end: Point2D(x: 0.0, y: 2.0))
        let west = Wall(start: .zero, end: Point2D(x: -2.0, y: 0.0))
        let south = Wall(start: .zero, end: Point2D(x: 0.0, y: -2.0))
        let diagonal = Wall(start: .zero, end: Point2D(x: 1.0, y: 1.0))

        #expect(abs(east.angle - 0.0) < tolerance)
        #expect(abs(north.angle - (.pi / 2.0)) < tolerance)
        #expect(abs(west.angle - .pi) < tolerance)
        #expect(abs(south.angle - (-.pi / 2.0)) < tolerance)
        #expect(abs(diagonal.angle - (.pi / 4.0)) < tolerance)
    }

    @Test("Room perimeter calculation")
    func roomPerimeter() {
        let walls = [
            Wall(start: Point2D(x: 0, y: 0), end: Point2D(x: 4, y: 0)),
            Wall(start: Point2D(x: 4, y: 0), end: Point2D(x: 4, y: 3)),
            Wall(start: Point2D(x: 4, y: 3), end: Point2D(x: 0, y: 3)),
            Wall(start: Point2D(x: 0, y: 3), end: Point2D(x: 0, y: 0))
        ]
        let room = Room(name: "Living Room", walls: walls)

        #expect(abs(room.perimeter - 14.0) < tolerance)
        #expect(abs(Room().perimeter - 0.0) < tolerance)
    }

    @Test("Codable JSON round-trip for Room with walls and openings")
    func codableRoundTrip() throws {
        let door = Opening(
            kind: .door,
            offsetFromStart: 1.2,
            width: 0.9,
            height: 2.05,
            sillHeight: 0.0
        )
        let window = Opening(
            kind: .window,
            offsetFromStart: 2.5,
            width: 1.5,
            height: 1.4,
            sillHeight: 0.85
        )
        let wall1 = Wall(
            start: Point2D(x: 0, y: 0),
            end: Point2D(x: 5, y: 0),
            thickness: 0.2,
            height: 2.7,
            openings: [door, window]
        )
        let wall2 = Wall(
            start: Point2D(x: 5, y: 0),
            end: Point2D(x: 5, y: 4),
            thickness: 0.15,
            height: 2.7
        )
        let original = Room(name: "Kitchen", walls: [wall1, wall2])

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Room.self, from: data)

        #expect(decoded == original)
        #expect(decoded.walls.count == 2)
        #expect(decoded.walls[0].openings.count == 2)
        #expect(decoded.walls[0].openings[0].kind == .door)
        #expect(decoded.walls[0].openings[1].sillHeight == 0.85)
    }
}

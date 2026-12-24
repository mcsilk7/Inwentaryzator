import Foundation
import Testing
@testable import InwentaryzacjaCore

@Suite("Geometry2D")
struct Geometry2DTests {
    private let tolerance = 1e-9

    @Test("Point2D vector operations")
    func vectorOperations() {
        let a = Point2D(x: 3, y: 4)
        let b = Point2D(x: 1, y: -2)

        #expect(abs(a.length - 5.0) < tolerance)
        #expect(abs(a.normalized.length - 1.0) < tolerance)
        #expect(Point2D.zero.normalized == .zero)
        #expect(a + b == Point2D(x: 4, y: 2))
        #expect(a - b == Point2D(x: 2, y: 6))
        #expect(a * 2.0 == Point2D(x: 6, y: 8))
        #expect(2.0 * a == Point2D(x: 6, y: 8))
        #expect(a / 2.0 == Point2D(x: 1.5, y: 2.0))
        #expect(-b == Point2D(x: -1, y: 2))
        #expect(abs(a.dot(a.perpendicular) - 0.0) < tolerance)
        #expect(abs(Point2D(x: 1, y: 0).cross(Point2D(x: 0, y: 1)) - 1.0) < tolerance)
    }

    @Test("Line intersection for perpendicular, angled, and parallel lines")
    func lineIntersection() throws {
        let perp = try #require(
            Geometry2D.lineIntersection(
                p1: Point2D(x: 0, y: 0),
                p2: Point2D(x: 4, y: 0),
                p3: Point2D(x: 2, y: -3),
                p4: Point2D(x: 2, y: 5)
            )
        )
        #expect(abs(perp.x - 2.0) < tolerance)
        #expect(abs(perp.y - 0.0) < tolerance)

        let parallel = Geometry2D.lineIntersection(
            p1: Point2D(x: 0, y: 0),
            p2: Point2D(x: 4, y: 0),
            p3: Point2D(x: 0, y: 2),
            p4: Point2D(x: 4, y: 2)
        )
        #expect(parallel == nil)
    }

    @Test("Segment intersection respects finite bounds")
    func segmentIntersection() throws {
        let hit = try #require(
            Geometry2D.segmentIntersection(
                p1: Point2D(x: 0, y: 0),
                p2: Point2D(x: 2, y: 2),
                p3: Point2D(x: 0, y: 2),
                p4: Point2D(x: 2, y: 0)
            )
        )
        #expect(abs(hit.x - 1.0) < tolerance)
        #expect(abs(hit.y - 1.0) < tolerance)

        let miss = Geometry2D.segmentIntersection(
            p1: Point2D(x: 0, y: 0),
            p2: Point2D(x: 1, y: 0),
            p3: Point2D(x: 2, y: -1),
            p4: Point2D(x: 2, y: 1)
        )
        #expect(miss == nil)
    }

    @Test("Point projection onto segment (interior and clamped endpoints)")
    func pointProjection() {
        let start = Point2D(x: 0, y: 0)
        let end = Point2D(x: 10, y: 0)

        let mid = Geometry2D.project(point: Point2D(x: 3, y: 4), ontoSegmentStart: start, end: end)
        #expect(abs(mid.closestPoint.x - 3.0) < tolerance)
        #expect(abs(mid.closestPoint.y - 0.0) < tolerance)
        #expect(abs(mid.parameter - 0.3) < tolerance)
        #expect(abs(mid.distance - 4.0) < tolerance)

        let before = Geometry2D.project(point: Point2D(x: -3, y: 4), ontoSegmentStart: start, end: end)
        #expect(before.closestPoint == start)
        #expect(abs(before.parameter - 0.0) < tolerance)
        #expect(abs(before.distance - 5.0) < tolerance)

        let after = Geometry2D.project(point: Point2D(x: 13, y: 4), ontoSegmentStart: start, end: end)
        #expect(after.closestPoint == end)
        #expect(abs(after.parameter - 1.0) < tolerance)
        #expect(abs(after.distance - 5.0) < tolerance)
    }

    @Test("Angle between vectors")
    func angleBetween() {
        let right = Geometry2D.angleBetween(Point2D(x: 1, y: 0), Point2D(x: 0, y: 1))
        let straight = Geometry2D.angleBetween(Point2D(x: 1, y: 0), Point2D(x: -1, y: 0))
        let acute = Geometry2D.angleBetween(Point2D(x: 1, y: 0), Point2D(x: 1, y: 1))

        #expect(abs(right - (.pi / 2.0)) < tolerance)
        #expect(abs(straight - .pi) < tolerance)
        #expect(abs(acute - (.pi / 4.0)) < tolerance)
    }

    @Test("Shoelace polygon area for rectangle, triangle, L-shape, and winding order")
    func shoelaceArea() {
        let ccwRect = [
            Point2D(x: 0, y: 0),
            Point2D(x: 5, y: 0),
            Point2D(x: 5, y: 3),
            Point2D(x: 0, y: 3)
        ]
        let cwRect = Array(ccwRect.reversed())

        #expect(abs(Geometry2D.signedArea(of: ccwRect) - 15.0) < tolerance)
        #expect(abs(Geometry2D.signedArea(of: cwRect) - (-15.0)) < tolerance)
        #expect(abs(Geometry2D.area(of: cwRect) - 15.0) < tolerance)

        // L-shaped room: 4x4 square minus 2x2 cutout = 12 m^2
        let lShape = [
            Point2D(x: 0, y: 0),
            Point2D(x: 4, y: 0),
            Point2D(x: 4, y: 2),
            Point2D(x: 2, y: 2),
            Point2D(x: 2, y: 4),
            Point2D(x: 0, y: 4)
        ]
        #expect(abs(Geometry2D.area(of: lShape) - 12.0) < tolerance)
        #expect(abs(Geometry2D.area(of: [Point2D.zero, Point2D(x: 1, y: 0)]) - 0.0) < tolerance)
    }
}

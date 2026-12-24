import Foundation

/// Low-level 2D computational geometry helpers.
public enum Geometry2D {
    /// Result of projecting a point onto a finite line segment.
    public struct SegmentProjection: Sendable, Hashable {
        /// Closest point on the segment.
        public let closestPoint: Point2D
        /// Normalized parameter along the segment, clamped to `[0, 1]`.
        public let parameter: Double
        /// Euclidean distance from the input point to `closestPoint`.
        public let distance: Double
    }

    /// Computes the intersection of two infinite lines defined by `(p1, p2)` and `(p3, p4)`.
    /// Returns `nil` if the lines are parallel or degenerate within `epsilon`.
    public static func lineIntersection(
        p1: Point2D,
        p2: Point2D,
        p3: Point2D,
        p4: Point2D,
        epsilon: Double = 1e-9
    ) -> Point2D? {
        let d1 = p2 - p1
        let d2 = p4 - p3
        let denom = d1.cross(d2)

        guard abs(denom) > epsilon else { return nil }

        let diff = p3 - p1
        let t = diff.cross(d2) / denom
        return p1 + d1 * t
    }

    /// Computes the intersection of two finite segments `(p1, p2)` and `(p3, p4)`.
    /// Returns `nil` if the segments do not intersect or are parallel within `epsilon`.
    public static func segmentIntersection(
        p1: Point2D,
        p2: Point2D,
        p3: Point2D,
        p4: Point2D,
        epsilon: Double = 1e-9
    ) -> Point2D? {
        let d1 = p2 - p1
        let d2 = p4 - p3
        let denom = d1.cross(d2)

        guard abs(denom) > epsilon else { return nil }

        let diff = p3 - p1
        let t = diff.cross(d2) / denom
        let u = diff.cross(d1) / denom

        guard t >= -epsilon, t <= 1.0 + epsilon,
              u >= -epsilon, u <= 1.0 + epsilon else {
            return nil
        }

        return p1 + d1 * t
    }

    /// Projects `point` onto the finite segment `[start, end]`.
    public static func project(
        point: Point2D,
        ontoSegmentStart start: Point2D,
        end: Point2D
    ) -> SegmentProjection {
        let ab = end - start
        let lenSq = ab.lengthSquared

        guard lenSq > 0 else {
            return SegmentProjection(
                closestPoint: start,
                parameter: 0,
                distance: point.distance(to: start)
            )
        }

        let rawT = (point - start).dot(ab) / lenSq
        let t = min(max(rawT, 0.0), 1.0)
        let closest = start + ab * t
        return SegmentProjection(
            closestPoint: closest,
            parameter: t,
            distance: point.distance(to: closest)
        )
    }

    /// Unsigned angle in radians in `[0, pi]` between two direction vectors.
    /// Returns `0` if either vector has zero length.
    public static func angleBetween(_ v1: Point2D, _ v2: Point2D) -> Double {
        let len1 = v1.length
        let len2 = v2.length
        guard len1 > 0, len2 > 0 else { return 0 }

        let cosTheta = min(max(v1.dot(v2) / (len1 * len2), -1.0), 1.0)
        return acos(cosTheta)
    }

    /// Signed area of a simple 2D polygon using the Shoelace formula.
    /// Positive for counter-clockwise winding, negative for clockwise winding.
    public static func signedArea(of vertices: [Point2D]) -> Double {
        guard vertices.count >= 3 else { return 0 }

        var sum = 0.0
        for i in 0..<vertices.count {
            let current = vertices[i]
            let next = vertices[(i + 1) % vertices.count]
            sum += current.cross(next)
        }
        return sum * 0.5
    }

    /// Unsigned area in square meters of a simple 2D polygon.
    public static func area(of vertices: [Point2D]) -> Double {
        abs(signedArea(of: vertices))
    }
}

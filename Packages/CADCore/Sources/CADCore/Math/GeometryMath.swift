import Foundation

/// Exact 2D computational geometry primitives in `Double` precision.
public enum GeometryMath {
    public static let defaultEpsilon: Double = 1e-9

    public struct SegmentProjection: Sendable, Hashable {
        public let closestPoint: Vec2
        /// Parameter along segment `[start, end]`, clamped to `[0, 1]`.
        public let t: Double
        /// Unclamped parameter along infinite line through `start` and `end`.
        public let unclampedT: Double
        public let distance: Double
    }

    public struct SegmentIntersectionResult: Sendable, Hashable {
        public let point: Vec2
        /// Parameter along first segment `[a1, a2]`.
        public let t: Double
        /// Parameter along second segment `[b1, b2]`.
        public let u: Double
    }

    /// Intersects two infinite lines `(a1, a2)` and `(b1, b2)`. Returns `nil` if parallel.
    public static func lineIntersection(
        a1: Vec2,
        a2: Vec2,
        b1: Vec2,
        b2: Vec2,
        epsilon: Double = defaultEpsilon
    ) -> SegmentIntersectionResult? {
        let d1 = a2 - a1
        let d2 = b2 - b1
        let denom = d1.cross(d2)
        guard abs(denom) > epsilon else { return nil }

        let diff = b1 - a1
        let t = diff.cross(d2) / denom
        let u = diff.cross(d1) / denom
        return SegmentIntersectionResult(point: a1 + d1 * t, t: t, u: u)
    }

    /// Intersects two finite segments `[a1, a2]` and `[b1, b2]`.
    public static func segmentIntersection(
        a1: Vec2,
        a2: Vec2,
        b1: Vec2,
        b2: Vec2,
        epsilon: Double = defaultEpsilon
    ) -> SegmentIntersectionResult? {
        guard let result = lineIntersection(a1: a1, a2: a2, b1: b1, b2: b2, epsilon: epsilon) else {
            return nil
        }
        guard result.t >= -epsilon, result.t <= 1.0 + epsilon,
              result.u >= -epsilon, result.u <= 1.0 + epsilon else {
            return nil
        }
        return result
    }

    /// Projects `point` onto finite segment `[start, end]`.
    public static func project(point: Vec2, ontoSegmentStart start: Vec2, end: Vec2) -> SegmentProjection {
        let ab = end - start
        let lenSq = ab.lengthSquared
        guard lenSq > 1e-18 else {
            return SegmentProjection(
                closestPoint: start,
                t: 0,
                unclampedT: 0,
                distance: point.distance(to: start)
            )
        }
        let rawT = (point - start).dot(ab) / lenSq
        let clampedT = min(max(rawT, 0.0), 1.0)
        let closest = start + ab * clampedT
        return SegmentProjection(
            closestPoint: closest,
            t: clampedT,
            unclampedT: rawT,
            distance: point.distance(to: closest)
        )
    }

    /// Signed area of a simple polygon using the Shoelace (Gauss) formula.
    /// Positive for counter-clockwise winding, negative for clockwise winding.
    public static func signedArea(of polygon: [Vec2]) -> Double {
        let n = polygon.count
        guard n >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<n {
            sum += polygon[i].cross(polygon[(i + 1) % n])
        }
        return sum * 0.5
    }

    /// Unsigned area in square meters of a simple polygon.
    public static func area(of polygon: [Vec2]) -> Double {
        abs(signedArea(of: polygon))
    }

    /// Centroid (center of mass) of a simple polygon. Falls back to vertex average if degenerate.
    public static func centroid(of polygon: [Vec2]) -> Vec2 {
        let n = polygon.count
        guard n > 0 else { return .zero }
        guard n >= 3 else {
            return polygon.reduce(.zero, +) / Double(n)
        }
        var cx = 0.0
        var cy = 0.0
        var twiceArea = 0.0
        for i in 0..<n {
            let p0 = polygon[i]
            let p1 = polygon[(i + 1) % n]
            let cross = p0.cross(p1)
            twiceArea += cross
            cx += (p0.x + p1.x) * cross
            cy += (p0.y + p1.y) * cross
        }
        guard abs(twiceArea) > 1e-12 else {
            return polygon.reduce(.zero, +) / Double(n)
        }
        let factor = 1.0 / (3.0 * twiceArea)
        return Vec2(cx * factor, cy * factor)
    }

    /// Ray-casting point-in-polygon test.
    public static func isPoint(_ point: Vec2, insidePolygon polygon: [Vec2]) -> Bool {
        let n = polygon.count
        guard n >= 3 else { return false }
        var inside = false
        var j = n - 1
        for i in 0..<n {
            let pi = polygon[i]
            let pj = polygon[j]
            let intersectsY = (pi.y > point.y) != (pj.y > point.y)
            if intersectsY {
                let xAtY = (pj.x - pi.x) * (point.y - pi.y) / (pj.y - pi.y) + pi.x
                if point.x < xAtY {
                    inside.toggle()
                }
            }
            j = i
        }
        return inside
    }

    /// Tests whether `p` lies strictly inside or on the boundary of triangle `(a, b, c)` (CCW).
    public static func isPoint(_ p: Vec2, inTriangle a: Vec2, _ b: Vec2, _ c: Vec2, epsilon: Double = 1e-10) -> Bool {
        let c1 = (b - a).cross(p - a)
        let c2 = (c - b).cross(p - b)
        let c3 = (a - c).cross(p - c)
        return c1 >= -epsilon && c2 >= -epsilon && c3 >= -epsilon
    }

    /// Triangulates a simple (convex or concave) polygon using Ear Clipping.
    /// Returns index triples `(i0, i1, i2)` referencing the input `polygon` array, oriented CCW.
    public static func triangulateEarClipping(_ polygon: [Vec2]) -> [(Int, Int, Int)] {
        let n = polygon.count
        guard n >= 3 else { return [] }
        if n == 3 {
            return signedArea(of: polygon) >= 0 ? [(0, 1, 2)] : [(0, 2, 1)]
        }

        // Work with CCW index ordering.
        let isCCW = signedArea(of: polygon) >= 0
        var remaining: [Int] = isCCW ? Array(0..<n) : Array((0..<n).reversed())
        var triangles: [(Int, Int, Int)] = []
        triangles.reserveCapacity(n - 2)

        // Remove consecutive duplicate or strictly collinear vertices from working list.
        var cleaned: [Int] = []
        for idx in remaining {
            if let last = cleaned.last, polygon[idx].distanceSquared(to: polygon[last]) < 1e-14 {
                continue
            }
            cleaned.append(idx)
        }
        if cleaned.count >= 2, let first = cleaned.first, let last = cleaned.last,
           polygon[first].distanceSquared(to: polygon[last]) < 1e-14 {
            cleaned.removeLast()
        }
        remaining = cleaned

        var guardIterations = 0
        let maxIterations = remaining.count * remaining.count + 16

        while remaining.count > 3 && guardIterations < maxIterations {
            guardIterations += 1
            var earFound = false
            let count = remaining.count

            for i in 0..<count {
                let prevIdx = remaining[(i + count - 1) % count]
                let currIdx = remaining[i]
                let nextIdx = remaining[(i + 1) % count]

                let a = polygon[prevIdx]
                let b = polygon[currIdx]
                let c = polygon[nextIdx]

                // Must be a strictly convex vertex (CCW turn).
                let cross = (b - a).cross(c - b)
                if cross <= 1e-12 {
                    continue
                }

                // Ensure no other remaining vertex lies inside triangle (a, b, c).
                var containsOther = false
                for j in 0..<count {
                    let testIdx = remaining[j]
                    if testIdx == prevIdx || testIdx == currIdx || testIdx == nextIdx {
                        continue
                    }
                    if isPoint(polygon[testIdx], inTriangle: a, b, c) {
                        containsOther = true
                        break
                    }
                }

                if !containsOther {
                    triangles.append((prevIdx, currIdx, nextIdx))
                    remaining.remove(at: i)
                    earFound = true
                    break
                }
            }

            if !earFound {
                // Fallback for nearly collinear vertices: clip the sharpest convex-or-flat ear.
                var bestI = 0
                var bestCross = -Double.greatestFiniteMagnitude
                for i in 0..<count {
                    let a = polygon[remaining[(i + count - 1) % count]]
                    let b = polygon[remaining[i]]
                    let c = polygon[remaining[(i + 1) % count]]
                    let cross = (b - a).cross(c - b)
                    if cross > bestCross {
                        bestCross = cross
                        bestI = i
                    }
                }
                let prevIdx = remaining[(bestI + count - 1) % count]
                let currIdx = remaining[bestI]
                let nextIdx = remaining[(bestI + 1) % count]
                if bestCross > 1e-12 {
                    triangles.append((prevIdx, currIdx, nextIdx))
                }
                remaining.remove(at: bestI)
            }
        }

        if remaining.count == 3 {
            triangles.append((remaining[0], remaining[1], remaining[2]))
        }

        return triangles
    }

    /// Normalizes an angle in radians to `[0, 2*pi)`.
    public static func normalizeAnglePositive(_ radians: Double) -> Double {
        let twoPi = 2.0 * .pi
        let mod = radians.truncatingRemainder(dividingBy: twoPi)
        return mod < 0 ? mod + twoPi : mod
    }

    /// Unsigned angle in `[0, pi]` between two vectors.
    public static func angleBetween(_ a: Vec2, _ b: Vec2) -> Double {
        let la = a.length
        let lb = b.length
        guard la > 1e-12, lb > 1e-12 else { return 0 }
        let cosTheta = min(max(a.dot(b) / (la * lb), -1.0), 1.0)
        return acos(cosTheta)
    }
}

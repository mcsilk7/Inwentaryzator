import Foundation

/// Represents the angle formed where two walls meet at a shared corner vertex.
public struct CornerAngle: Codable, Sendable, Hashable {
    public let vertex: Point2D
    public let firstWallID: UUID
    public let secondWallID: UUID
    /// Angle in radians in `[0, pi]`.
    public let angleRadians: Double

    /// Angle in degrees in `[0, 180]`.
    public var angleDegrees: Double {
        angleRadians * 180.0 / .pi
    }

    public init(
        vertex: Point2D,
        firstWallID: UUID,
        secondWallID: UUID,
        angleRadians: Double
    ) {
        self.vertex = vertex
        self.firstWallID = firstWallID
        self.secondWallID = secondWallID
        self.angleRadians = angleRadians
    }
}

/// High-level 2D geometric analysis for rooms and wall collections.
public enum RoomGeometry {
    /// Extracts an ordered closed polygon of floor vertices from an unordered set of walls.
    ///
    /// Handles walls stored in arbitrary order or reversed orientation (`start`/`end` swapped).
    /// Returns an empty array if the walls do not form a closed loop of at least 3 vertices
    /// within `tolerance` (meters).
    public static func orderedBoundaryVertices(
        from walls: [Wall],
        tolerance: Double = 0.05
    ) -> [Point2D] {
        guard walls.count >= 3 else { return [] }

        var visited = Array(repeating: false, count: walls.count)
        visited[0] = true

        let firstStart = walls[0].start
        var currentEnd = walls[0].end
        var vertices: [Point2D] = [firstStart]

        while true {
            var bestIndex: Int?
            var bestDistance = Double.greatestFiniteMagnitude
            var matchIsStart = true

            for i in 0..<walls.count where !visited[i] {
                let dStart = currentEnd.distance(to: walls[i].start)
                if dStart <= tolerance && dStart < bestDistance {
                    bestDistance = dStart
                    bestIndex = i
                    matchIsStart = true
                }

                let dEnd = currentEnd.distance(to: walls[i].end)
                if dEnd <= tolerance && dEnd < bestDistance {
                    bestDistance = dEnd
                    bestIndex = i
                    matchIsStart = false
                }
            }

            guard let nextIndex = bestIndex else { break }

            visited[nextIndex] = true
            let nextWall = walls[nextIndex]

            if matchIsStart {
                vertices.append(currentEnd.midpoint(to: nextWall.start))
                currentEnd = nextWall.end
            } else {
                vertices.append(currentEnd.midpoint(to: nextWall.end))
                currentEnd = nextWall.start
            }
        }

        guard vertices.count >= 3, currentEnd.distance(to: firstStart) <= tolerance else {
            return []
        }

        // Refine closing vertex to midpoint between firstStart and final currentEnd.
        vertices[0] = firstStart.midpoint(to: currentEnd)
        return vertices
    }

    /// Computes the floor area in square meters for a closed set of walls.
    /// Returns `0` if the walls do not form a closed polygon within `tolerance`.
    public static func area(
        of walls: [Wall],
        tolerance: Double = 0.05
    ) -> Double {
        let vertices = orderedBoundaryVertices(from: walls, tolerance: tolerance)
        return Geometry2D.area(of: vertices)
    }

    /// Computes angles between all pairs of walls that meet at a shared corner within `tolerance`.
    public static func cornerAngles(
        for walls: [Wall],
        tolerance: Double = 0.05
    ) -> [CornerAngle] {
        guard walls.count >= 2 else { return [] }

        var results: [CornerAngle] = []

        for i in 0..<walls.count {
            for j in (i + 1)..<walls.count {
                let a = walls[i]
                let b = walls[j]

                let pairs: [(Point2D, Point2D, Point2D, Point2D)] = [
                    (a.start, a.end, b.start, b.end),
                    (a.start, a.end, b.end, b.start),
                    (a.end, a.start, b.start, b.end),
                    (a.end, a.start, b.end, b.start)
                ]

                for (aShared, aOther, bShared, bOther) in pairs {
                    if aShared.distance(to: bShared) <= tolerance {
                        let vA = aOther - aShared
                        let vB = bOther - bShared
                        let angle = Geometry2D.angleBetween(vA, vB)
                        let vertex = aShared.midpoint(to: bShared)
                        results.append(
                            CornerAngle(
                                vertex: vertex,
                                firstWallID: a.id,
                                secondWallID: b.id,
                                angleRadians: angle
                            )
                        )
                        break
                    }
                }
            }
        }

        return results
    }
}

public extension Room {
    /// Returns a copy of this room with adjacent wall corners snapped closed.
    func withSnappedCorners(
        maxSnapDistance: Double = 0.25,
        parallelAngleTolerance: Double = 0.05
    ) -> Room {
        Room(
            id: id,
            name: name,
            walls: CornerSnapper.snap(
                walls: walls,
                maxSnapDistance: maxSnapDistance,
                parallelAngleTolerance: parallelAngleTolerance
            )
        )
    }

    /// Ordered vertices of the closed floor boundary, or empty if the room is not closed.
    func floorVertices(tolerance: Double = 0.05) -> [Point2D] {
        RoomGeometry.orderedBoundaryVertices(from: walls, tolerance: tolerance)
    }

    /// Floor area in square meters, or `0` if the room boundary is not closed.
    func area(tolerance: Double = 0.05) -> Double {
        RoomGeometry.area(of: walls, tolerance: tolerance)
    }

    /// Angles at all corners where two walls meet within `tolerance`.
    func cornerAngles(tolerance: Double = 0.05) -> [CornerAngle] {
        RoomGeometry.cornerAngles(for: walls, tolerance: tolerance)
    }
}

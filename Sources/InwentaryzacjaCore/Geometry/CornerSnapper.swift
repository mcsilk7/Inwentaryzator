import Foundation

/// Closes small gaps and overshoots between adjacent wall endpoints (common in raw RoomPlan scans).
public enum CornerSnapper {
    private enum EndpointKind {
        case start
        case end
    }

    private struct EndpointRef {
        let wallIndex: Int
        let kind: EndpointKind
        let point: Point2D
    }

    /// Snaps wall endpoints that lie within `maxSnapDistance` (meters) of each other.
    ///
    /// - For a 2-wall corner whose walls are not nearly parallel (angle > `parallelAngleTolerance`),
    ///   both endpoints are snapped to the exact line intersection if it lies within `maxSnapDistance`.
    /// - Otherwise, endpoints in the cluster are snapped to their centroid.
    /// - Opening `offsetFromStart` values are adjusted whenever a wall's `start` point moves,
    ///   preserving each opening's physical position along the wall.
    public static func snap(
        walls: [Wall],
        maxSnapDistance: Double = 0.25,
        parallelAngleTolerance: Double = 0.05
    ) -> [Wall] {
        guard walls.count >= 2, maxSnapDistance > 0 else { return walls }

        var endpoints: [EndpointRef] = []
        endpoints.reserveCapacity(walls.count * 2)
        for (index, wall) in walls.enumerated() {
            endpoints.append(EndpointRef(wallIndex: index, kind: .start, point: wall.start))
            endpoints.append(EndpointRef(wallIndex: index, kind: .end, point: wall.end))
        }

        // Union-Find to group endpoints from distinct walls within `maxSnapDistance`.
        var parent = Array(0..<endpoints.count)

        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root {
                root = parent[root]
            }
            var curr = x
            while parent[curr] != root {
                let next = parent[curr]
                parent[curr] = root
                curr = next
            }
            return root
        }

        func unite(_ a: Int, _ b: Int) {
            let ra = find(a)
            let rb = find(b)
            if ra != rb {
                parent[rb] = ra
            }
        }

        for i in 0..<endpoints.count {
            for j in (i + 1)..<endpoints.count {
                guard endpoints[i].wallIndex != endpoints[j].wallIndex else { continue }
                if endpoints[i].point.distance(to: endpoints[j].point) <= maxSnapDistance {
                    unite(i, j)
                }
            }
        }

        var clusters: [Int: [EndpointRef]] = [:]
        for i in 0..<endpoints.count {
            clusters[find(i), default: []].append(endpoints[i])
        }

        var updatedWalls = walls
        let sinTolerance = sin(parallelAngleTolerance)

        for cluster in clusters.values where cluster.count >= 2 {
            let targetPoint: Point2D

            if cluster.count == 2 {
                let first = cluster[0]
                let second = cluster[1]
                let wallA = walls[first.wallIndex]
                let wallB = walls[second.wallIndex]
                let dirA = (wallA.end - wallA.start).normalized
                let dirB = (wallB.end - wallB.start).normalized

                if abs(dirA.cross(dirB)) > sinTolerance,
                   let intersection = Geometry2D.lineIntersection(
                       p1: wallA.start,
                       p2: wallA.end,
                       p3: wallB.start,
                       p4: wallB.end
                   ),
                   intersection.distance(to: first.point) <= maxSnapDistance,
                   intersection.distance(to: second.point) <= maxSnapDistance
                {
                    targetPoint = intersection
                } else {
                    targetPoint = first.point.midpoint(to: second.point)
                }
            } else {
                let sum = cluster.reduce(Point2D.zero) { $0 + $1.point }
                targetPoint = sum / Double(cluster.count)
            }

            for ref in cluster {
                switch ref.kind {
                case .start:
                    updatedWalls[ref.wallIndex].start = targetPoint
                case .end:
                    updatedWalls[ref.wallIndex].end = targetPoint
                }
            }
        }

        // Preserve physical opening positions along walls whose `start` shifted.
        for i in 0..<walls.count {
            let oldWall = walls[i]
            guard !oldWall.openings.isEmpty else { continue }

            let deltaStart = updatedWalls[i].start - oldWall.start
            guard deltaStart.lengthSquared > 0 else { continue }

            let oldDirection = (oldWall.end - oldWall.start).normalized
            let shift = deltaStart.dot(oldDirection)

            if shift != 0 {
                updatedWalls[i].openings = updatedWalls[i].openings.map { opening in
                    var adjusted = opening
                    adjusted.offsetFromStart -= shift
                    return adjusted
                }
            }
        }

        return updatedWalls
    }
}

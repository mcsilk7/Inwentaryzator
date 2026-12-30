import Foundation

/// Automatically detects minimal closed rooms in a planar `CADGraph` using half-edge face traversal,
/// computes exact floor area via the Shoelace formula, and triangulates each room using Ear Clipping.
public enum CycleDetector {
    private struct HalfEdge: Hashable {
        let from: UUID
        let to: UUID
    }

    private struct OutgoingEdge {
        let to: UUID
        let angle: Double
    }

    /// Detects all minimal enclosed room faces in `graph`.
    ///
    /// - Excludes the unbounded outer face (negative signed area in CCW traversal).
    /// - Handles multi-room floorplans with shared partition walls, L-shaped concave rooms,
    ///   and ignores open/dangling spur walls.
    public static func detectRooms(
        in graph: CADGraph,
        minimumAreaSqM: Double = 0.05
    ) -> [Room] {
        // 1. Build adjacency lists of outgoing half-edges sorted CCW by polar angle.
        var outgoing: [UUID: [OutgoingEdge]] = [:]

        for wall in graph.walls.values {
            guard let pStart = graph.vertices[wall.startVertexID]?.position,
                  let pEnd = graph.vertices[wall.endVertexID]?.position,
                  wall.startVertexID != wall.endVertexID else {
                continue
            }
            let d = pEnd - pStart
            guard d.length > 1e-6 else { continue }

            outgoing[wall.startVertexID, default: []].append(
                OutgoingEdge(to: wall.endVertexID, angle: GeometryMath.normalizeAnglePositive(d.angle))
            )
            outgoing[wall.endVertexID, default: []].append(
                OutgoingEdge(to: wall.startVertexID, angle: GeometryMath.normalizeAnglePositive((-d).angle))
            )
        }

        // Sort each vertex's outgoing edges CCW and build fast index lookup.
        var sortedOutgoing: [UUID: [UUID]] = [:]
        var edgeIndex: [HalfEdge: Int] = [:]

        for (vID, edges) in outgoing {
            let sorted = edges.sorted { $0.angle < $1.angle }
            let targets = sorted.map(\.to)
            sortedOutgoing[vID] = targets
            for (idx, target) in targets.enumerated() {
                edgeIndex[HalfEdge(from: vID, to: target)] = idx
            }
        }

        // 2. Traverse all unvisited half-edges to trace planar faces.
        var visited: Set<HalfEdge> = []
        var detectedRooms: [Room] = []
        var seenCanonicalCycles: Set<[UUID]> = []

        // Sort vertex IDs deterministically so room ordering is reproducible across runs.
        let orderedVertices = sortedOutgoing.keys.sorted { $0.uuidString < $1.uuidString }

        for startV in orderedVertices {
            guard let neighbors = sortedOutgoing[startV] else { continue }
            for nextV in neighbors {
                let initial = HalfEdge(from: startV, to: nextV)
                guard !visited.contains(initial) else { continue }

                var cycleEdges: [HalfEdge] = []
                var current = initial
                var closed = false
                let maxSteps = max(graph.walls.count * 2 + 4, 16)

                for _ in 0..<maxSteps {
                    if visited.contains(current) {
                        break
                    }
                    visited.insert(current)
                    cycleEdges.append(current)

                    // Find twin (current.to -> current.from) in `current.to`'s CCW outgoing list.
                    let twin = HalfEdge(from: current.to, to: current.from)
                    guard let targets = sortedOutgoing[current.to],
                          let twinIdx = edgeIndex[twin],
                          !targets.isEmpty else {
                        break
                    }

                    // Turn as sharply LEFT as possible: pick the previous entry in CCW order.
                    let nextIdx = (twinIdx - 1 + targets.count) % targets.count
                    let nextTarget = targets[nextIdx]
                    let nextEdge = HalfEdge(from: current.to, to: nextTarget)

                    if nextEdge == initial {
                        closed = true
                        break
                    }
                    current = nextEdge
                }

                guard closed else { continue }

                // Strip dangling spur filaments (pairs of twin edges u->v followed by v->u).
                let cleanedVertexIDs = stripSpurs(from: cycleEdges.map(\.from))
                guard cleanedVertexIDs.count >= 3 else { continue }

                let points = cleanedVertexIDs.compactMap { graph.vertices[$0]?.position }
                guard points.count == cleanedVertexIDs.count else { continue }

                // Interior minimal cycles in CCW traversal have strictly POSITIVE signed area.
                // The outer unbounded face has NEGATIVE signed area and is discarded here.
                let signedArea = GeometryMath.signedArea(of: points)
                guard signedArea >= minimumAreaSqM else { continue }

                // Deduplicate canonical cycle representation.
                let canonical = canonicalCycle(cleanedVertexIDs)
                guard seenCanonicalCycles.insert(canonical).inserted else { continue }

                var perimeter = 0.0
                for i in 0..<points.count {
                    perimeter += points[i].distance(to: points[(i + 1) % points.count])
                }

                let centroid = GeometryMath.centroid(of: points)
                let rawTriangles = GeometryMath.triangulateEarClipping(points)
                let triangles = rawTriangles.map { TriangleIndices($0.0, $0.1, $0.2) }

                // Estimate ceiling height from average height of boundary walls.
                var heightSum = 0.0
                var heightCount = 0
                for i in 0..<cleanedVertexIDs.count {
                    let a = cleanedVertexIDs[i]
                    let b = cleanedVertexIDs[(i + 1) % cleanedVertexIDs.count]
                    if let wall = graph.existingWall(between: a, and: b) {
                        heightSum += wall.height
                        heightCount += 1
                    }
                }
                let ceilingHeight = heightCount > 0 ? heightSum / Double(heightCount) : 2.65

                detectedRooms.append(
                    Room(
                        name: "Room \(detectedRooms.count + 1)",
                        vertexIDs: cleanedVertexIDs,
                        boundaryPoints: points,
                        area: signedArea,
                        perimeter: perimeter,
                        centroid: centroid,
                        triangles: triangles,
                        ceilingHeight: ceilingHeight
                    )
                )
            }
        }

        // Deterministic sort by centroid position (bottom-to-top, left-to-right).
        detectedRooms.sort { lhs, rhs in
            if abs(lhs.centroid.y - rhs.centroid.y) > 0.1 {
                return lhs.centroid.y < rhs.centroid.y
            }
            return lhs.centroid.x < rhs.centroid.x
        }

        return detectedRooms
    }

    /// Removes back-and-forth spur folds (`... -> a -> b -> a -> ...`) from a closed cyclic vertex list.
    private static func stripSpurs(from vertices: [UUID]) -> [UUID] {
        var list = vertices
        var changed = true
        while changed && list.count >= 3 {
            changed = false
            var i = 0
            while i < list.count && list.count >= 3 {
                let prev = list[(i - 1 + list.count) % list.count]
                let next = list[(i + 1) % list.count]
                if prev == next {
                    // Remove the spur tip `list[i]` and the duplicate return vertex `list[(i + 1) % count]`.
                    let nextIdx = (i + 1) % list.count
                    if nextIdx > i {
                        list.remove(at: nextIdx)
                        list.remove(at: i)
                    } else {
                        list.remove(at: i)
                        list.remove(at: nextIdx)
                    }
                    changed = true
                    break
                }
                i += 1
            }
        }
        return list
    }

    /// Rotates a cyclic vertex ID list so the lexicographically smallest UUID comes first.
    private static func canonicalCycle(_ ids: [UUID]) -> [UUID] {
        guard let minIdx = ids.indices.min(by: { ids[$0].uuidString < ids[$1].uuidString }) else {
            return ids
        }
        return Array(ids[minIdx...]) + Array(ids[..<minIdx])
    }
}

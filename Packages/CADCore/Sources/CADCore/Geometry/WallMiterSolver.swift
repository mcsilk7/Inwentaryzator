import Foundation

/// Resolved 2D polygon geometry for a single wall segment (with mitered ends and opening cutouts).
public struct SolvedWallGeometry: Sendable, Hashable {
    public let wallID: UUID
    public let startCenter: Vec2
    public let endCenter: Vec2
    public let startLeft: Vec2
    public let startRight: Vec2
    public let endLeft: Vec2
    public let endRight: Vec2
    /// Full mitered wall outline in CCW order (without opening cutouts).
    public let fullOutline: [Vec2]
    /// Solid wall sub-polygons in CCW order after subtracting door/window openings.
    public let solidPolygons: [[Vec2]]
    /// Triangulated vertices (triples of `Vec2`) covering all `solidPolygons` for GPU rendering.
    public let triangles: [(Vec2, Vec2, Vec2)]

    public static func == (lhs: SolvedWallGeometry, rhs: SolvedWallGeometry) -> Bool {
        lhs.wallID == rhs.wallID &&
        lhs.startCenter == rhs.startCenter &&
        lhs.endCenter == rhs.endCenter &&
        lhs.startLeft == rhs.startLeft &&
        lhs.startRight == rhs.startRight &&
        lhs.endLeft == rhs.endLeft &&
        lhs.endRight == rhs.endRight &&
        lhs.fullOutline == rhs.fullOutline &&
        lhs.solidPolygons == rhs.solidPolygons
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(wallID)
        hasher.combine(startCenter)
        hasher.combine(endCenter)
        hasher.combine(fullOutline)
    }
}

/// Computes exact mitered wall polygons for L-corners, obtuse/acute joints, T-junctions,
/// X-crossings, and free ends in a `CADGraph`.
public enum WallMiterSolver {
    /// Maximum miter extension factor relative to wall half-thickness before beveling acute corners.
    public static let defaultMiterLimit: Double = 2.5

    private struct OutgoingHalfEdge {
        let wallID: UUID
        let isWallStart: Bool
        let direction: Vec2
        let angle: Double
        let halfThickness: Double
    }

    private struct MiterEnd {
        let left: Vec2
        let right: Vec2
    }

    /// Solves clean mitered polygons for all visible (or all) walls in `graph`.
    public static func solve(
        graph: CADGraph,
        visibleLayersOnly: Bool = false,
        miterLimit: Double = defaultMiterLimit
    ) -> [UUID: SolvedWallGeometry] {
        // 1. Collect outgoing half-edges at every vertex, sorted CCW by polar angle.
        var outgoingByVertex: [UUID: [OutgoingHalfEdge]] = [:]

        for wall in graph.walls.values {
            if visibleLayersOnly && !graph.isLayerVisible(wall.layerID) {
                continue
            }
            guard let startPos = graph.vertices[wall.startVertexID]?.position,
                  let endPos = graph.vertices[wall.endVertexID]?.position else {
                continue
            }
            let vec = endPos - startPos
            guard vec.length > 1e-6 else { continue }
            let dir = vec.normalized
            let halfT = wall.thickness * 0.5

            outgoingByVertex[wall.startVertexID, default: []].append(
                OutgoingHalfEdge(
                    wallID: wall.id,
                    isWallStart: true,
                    direction: dir,
                    angle: GeometryMath.normalizeAnglePositive(dir.angle),
                    halfThickness: halfT
                )
            )
            let revDir = -dir
            outgoingByVertex[wall.endVertexID, default: []].append(
                OutgoingHalfEdge(
                    wallID: wall.id,
                    isWallStart: false,
                    direction: revDir,
                    angle: GeometryMath.normalizeAnglePositive(revDir.angle),
                    halfThickness: halfT
                )
            )
        }

        // 2. Compute left & right miter corners for every half-edge around its vertex.
        // Keyed by (wallID, isWallStart).
        var startMiter: [UUID: MiterEnd] = [:]
        var endMiter: [UUID: MiterEnd] = [:]

        for (vertexID, unsortedEdges) in outgoingByVertex {
            guard let vertexPos = graph.vertices[vertexID]?.position else { continue }
            let edges = unsortedEdges.sorted { $0.angle < $1.angle }
            let k = edges.count

            if k == 1 {
                let e = edges[0]
                let left = vertexPos + e.direction.perpendicularCCW * e.halfThickness
                let right = vertexPos + e.direction.perpendicularCW * e.halfThickness
                store(MiterEnd(left: left, right: right), for: e, startMiter: &startMiter, endMiter: &endMiter)
                continue
            }

            // For k >= 2: between edge[i] and edge[(i + 1) % k], edge[i]'s LEFT side meets edge[next]'s RIGHT side.
            var leftCorner = Array(repeating: vertexPos, count: k)
            var rightCorner = Array(repeating: vertexPos, count: k)

            for i in 0..<k {
                let next = (i + 1) % k
                let eCurr = edges[i]
                let eNext = edges[next]

                let currLeftOrigin = vertexPos + eCurr.direction.perpendicularCCW * eCurr.halfThickness
                let nextRightOrigin = vertexPos + eNext.direction.perpendicularCW * eNext.halfThickness

                let cross = eCurr.direction.cross(eNext.direction)
                let maxHalfT = max(eCurr.halfThickness, eNext.halfThickness)
                let maxOffset = maxHalfT * miterLimit

                let jointPoint: Vec2
                if abs(cross) > 1e-4,
                   let hit = GeometryMath.lineIntersection(
                       a1: currLeftOrigin,
                       a2: currLeftOrigin + eCurr.direction,
                       b1: nextRightOrigin,
                       b2: nextRightOrigin + eNext.direction,
                       epsilon: 1e-9
                   )
                {
                    let offsetVec = hit.point - vertexPos
                    let dist = offsetVec.length
                    if dist <= maxOffset {
                        jointPoint = hit.point
                    } else {
                        jointPoint = vertexPos + offsetVec.normalized * maxOffset
                    }
                } else {
                    // Collinear / 180-degree opposite walls (e.g., straight run or back of a T-junction).
                    jointPoint = currLeftOrigin.midpoint(to: nextRightOrigin)
                }

                leftCorner[i] = jointPoint
                rightCorner[next] = jointPoint
            }

            for i in 0..<k {
                let e = edges[i]
                store(
                    MiterEnd(left: leftCorner[i], right: rightCorner[i]),
                    for: e,
                    startMiter: &startMiter,
                    endMiter: &endMiter
                )
            }
        }

        // 3. Assemble clean CCW wall polygons, apply opening cutouts, and triangulate.
        var solved: [UUID: SolvedWallGeometry] = [:]

        for wall in graph.walls.values {
            if visibleLayersOnly && !graph.isLayerVisible(wall.layerID) {
                continue
            }
            guard let startPos = graph.vertices[wall.startVertexID]?.position,
                  let endPos = graph.vertices[wall.endVertexID]?.position,
                  let sMiter = startMiter[wall.id],
                  let eMiter = endMiter[wall.id] else {
                continue
            }

            let wallVec = endPos - startPos
            let wallLen = wallVec.length
            guard wallLen > 1e-6 else { continue }
            let dir = wallVec.normalized
            let leftNormal = dir.perpendicularCCW
            let halfT = wall.thickness * 0.5

            // Remember: at `endVertex`, outgoing direction is `-dir`,
            // so wall's LEFT (+leftNormal) is `eMiter.right`, and wall's RIGHT (-leftNormal) is `eMiter.left`.
            let startLeft = sMiter.left
            let startRight = sMiter.right
            let endLeft = eMiter.right
            let endRight = eMiter.left

            // 6-vertex wedge polygon partitions L, T, and X junctions with zero gaps and zero overlaps.
            let fullOutline = deduplicatePolygon([
                startPos,
                startRight,
                endRight,
                endPos,
                endLeft,
                startLeft
            ])

            let hostedOpenings = graph.openings(onWall: wall.id)
            let solidPolygons: [[Vec2]]

            if hostedOpenings.isEmpty {
                solidPolygons = [fullOutline]
            } else {
                solidPolygons = buildCutoutPolygons(
                    startPos: startPos,
                    endPos: endPos,
                    dir: dir,
                    leftNormal: leftNormal,
                    halfThickness: halfT,
                    wallLength: wallLen,
                    startLeft: startLeft,
                    startRight: startRight,
                    endLeft: endLeft,
                    endRight: endRight,
                    openings: hostedOpenings
                )
            }

            var triangles: [(Vec2, Vec2, Vec2)] = []
            for poly in solidPolygons {
                let indices = GeometryMath.triangulateEarClipping(poly)
                for (i0, i1, i2) in indices {
                    triangles.append((poly[i0], poly[i1], poly[i2]))
                }
            }

            solved[wall.id] = SolvedWallGeometry(
                wallID: wall.id,
                startCenter: startPos,
                endCenter: endPos,
                startLeft: startLeft,
                startRight: startRight,
                endLeft: endLeft,
                endRight: endRight,
                fullOutline: fullOutline,
                solidPolygons: solidPolygons,
                triangles: triangles
            )
        }

        return solved
    }

    /// Computes solid `[start, end]` intervals along `[0, wallLength]` excluding openings.
    public static func solidWallIntervals(
        wallLength: Double,
        openings: [Opening]
    ) -> [(Double, Double)] {
        guard wallLength > 1e-6 else { return [] }
        guard !openings.isEmpty else { return [(0.0, wallLength)] }

        let cuts: [(Double, Double)] = openings
            .compactMap { op in
                let a = max(0.0, op.offsetFromStart - op.width * 0.5)
                let b = min(wallLength, op.offsetFromStart + op.width * 0.5)
                return b > a + 1e-6 ? (a, b) : nil
            }
            .sorted { $0.0 < $1.0 }

        var merged: [(Double, Double)] = []
        for c in cuts {
            if let last = merged.last, c.0 <= last.1 {
                merged[merged.count - 1] = (last.0, max(last.1, c.1))
            } else {
                merged.append(c)
            }
        }

        var solids: [(Double, Double)] = []
        var cursor = 0.0
        for cut in merged {
            if cut.0 > cursor + 1e-6 {
                solids.append((cursor, cut.0))
            }
            cursor = max(cursor, cut.1)
        }
        if wallLength > cursor + 1e-6 {
            solids.append((cursor, wallLength))
        }
        return solids
    }

    // MARK: - Helpers

    private static func store(
        _ miter: MiterEnd,
        for edge: OutgoingHalfEdge,
        startMiter: inout [UUID: MiterEnd],
        endMiter: inout [UUID: MiterEnd]
    ) {
        if edge.isWallStart {
            startMiter[edge.wallID] = miter
        } else {
            endMiter[edge.wallID] = miter
        }
    }

    private static func buildCutoutPolygons(
        startPos: Vec2,
        endPos: Vec2,
        dir: Vec2,
        leftNormal: Vec2,
        halfThickness: Double,
        wallLength: Double,
        startLeft: Vec2,
        startRight: Vec2,
        endLeft: Vec2,
        endRight: Vec2,
        openings: [Opening]
    ) -> [[Vec2]] {
        let intervals = solidWallIntervals(wallLength: wallLength, openings: openings)
        var result: [[Vec2]] = []

        for (segStart, segEnd) in intervals {
            let atWallStart = segStart <= 1e-5
            let atWallEnd = segEnd >= wallLength - 1e-5

            let pStartCenter = startPos + dir * segStart
            let pEndCenter = startPos + dir * segEnd

            let sL = atWallStart ? startLeft : (pStartCenter + leftNormal * halfThickness)
            let sR = atWallStart ? startRight : (pStartCenter - leftNormal * halfThickness)
            let eL = atWallEnd ? endLeft : (pEndCenter + leftNormal * halfThickness)
            let eR = atWallEnd ? endRight : (pEndCenter - leftNormal * halfThickness)

            var pts: [Vec2] = []
            if atWallStart { pts.append(startPos) }
            pts.append(sR)
            pts.append(eR)
            if atWallEnd { pts.append(endPos) }
            pts.append(eL)
            pts.append(sL)

            let poly = deduplicatePolygon(pts)
            if poly.count >= 3 {
                result.append(poly)
            }
        }

        return result
    }

    private static func deduplicatePolygon(_ points: [Vec2]) -> [Vec2] {
        var cleaned: [Vec2] = []
        cleaned.reserveCapacity(points.count)
        for p in points {
            if let last = cleaned.last, p.distanceSquared(to: last) < 1e-12 {
                continue
            }
            cleaned.append(p)
        }
        if cleaned.count >= 2, let first = cleaned.first, let last = cleaned.last,
           first.distanceSquared(to: last) < 1e-12 {
            cleaned.removeLast()
        }
        return cleaned
    }
}

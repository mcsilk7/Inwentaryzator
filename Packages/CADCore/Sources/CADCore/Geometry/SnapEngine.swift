import Foundation

/// Visual guide line emitted by `SnapEngine` (e.g., extension line or angle-lock ray).
public struct SnapGuideLine: Sendable, Hashable {
    public let start: Vec2
    public let end: Vec2

    public init(start: Vec2, end: Vec2) {
        self.start = start
        self.end = end
    }
}

/// Kind of geometric snap resolved by `SnapEngine`, ordered by priority.
public enum SnapKind: Int, Codable, Sendable, Hashable, Comparable {
    case endpoint = 0
    case intersection = 1
    case midpoint = 2
    case perpendicular = 3
    case extensionLine = 4
    case angleLock = 5
    case grid = 6
    case none = 7

    public static func < (lhs: SnapKind, rhs: SnapKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Result of resolving a cursor/finger/Pencil position through `SnapEngine`.
public struct SnapResult: Sendable, Hashable {
    public let point: Vec2
    public let kind: SnapKind
    public let guideLines: [SnapGuideLine]
    public let snappedEntityID: UUID?

    public init(
        point: Vec2,
        kind: SnapKind,
        guideLines: [SnapGuideLine] = [],
        snappedEntityID: UUID? = nil
    ) {
        self.point = point
        self.kind = kind
        self.guideLines = guideLines
        self.snappedEntityID = snappedEntityID
    }
}

/// Configuration options for `SnapEngine`.
public struct SnapOptions: Sendable, Hashable {
    /// Maximum world-space search radius in meters (typically scaled from screen pixels via camera).
    public var snapRadius: Double
    public var enableEndpoint: Bool
    public var enableIntersection: Bool
    public var enableMidpoint: Bool
    public var enablePerpendicular: Bool
    public var enableExtension: Bool
    public var enableAngleLock: Bool
    /// Angle lock increment in degrees (15°, 45°, or 90°).
    public var angleLockIncrementDegrees: Double
    /// Angular capture window in degrees around each locked angle.
    public var angleLockToleranceDegrees: Double
    public var enableGrid: Bool
    /// Grid spacing in meters (e.g., 0.05 m = 5 cm).
    public var gridSpacing: Double

    public init(
        snapRadius: Double = 0.20,
        enableEndpoint: Bool = true,
        enableIntersection: Bool = true,
        enableMidpoint: Bool = true,
        enablePerpendicular: Bool = true,
        enableExtension: Bool = true,
        enableAngleLock: Bool = true,
        angleLockIncrementDegrees: Double = 15.0,
        angleLockToleranceDegrees: Double = 4.0,
        enableGrid: Bool = true,
        gridSpacing: Double = 0.05
    ) {
        self.snapRadius = snapRadius
        self.enableEndpoint = enableEndpoint
        self.enableIntersection = enableIntersection
        self.enableMidpoint = enableMidpoint
        self.enablePerpendicular = enablePerpendicular
        self.enableExtension = enableExtension
        self.enableAngleLock = enableAngleLock
        self.angleLockIncrementDegrees = angleLockIncrementDegrees
        self.angleLockToleranceDegrees = angleLockToleranceDegrees
        self.enableGrid = enableGrid
        self.gridSpacing = gridSpacing
    }
}

/// Precision CAD snapping engine supporting Endpoint, Intersection, Midpoint, Perpendicular,
/// Extension lines, Angle Lock (15°/45°/90°), and Grid snapping.
public enum SnapEngine {
    public static func snap(
        rawPoint: Vec2,
        anchorPoint: Vec2? = nil,
        in graph: CADGraph,
        spatialIndex: CADSpatialIndex? = nil,
        options: SnapOptions = SnapOptions(),
        ignoringVertexIDs: Set<UUID> = [],
        ignoringWallIDs: Set<UUID> = []
    ) -> SnapResult {
        let radius = options.snapRadius
        let searchRect = Rect2D(point: rawPoint, radius: max(radius * 4.0, 2.0))

        // Gather nearby vertices and walls via Quadtree if available, or scan visible entities.
        let nearbyVertices: [Vertex]
        let nearbyWalls: [(Wall, Vec2, Vec2)]

        if let index = spatialIndex {
            let entities = index.query(in: searchRect)
            var vSet: [Vertex] = []
            var wSet: [(Wall, Vec2, Vec2)] = []
            for entity in entities {
                switch entity {
                case .vertex(let id) where !ignoringVertexIDs.contains(id):
                    if let v = graph.vertices[id] { vSet.append(v) }
                case .wall(let id) where !ignoringWallIDs.contains(id):
                    if let w = graph.walls[id], graph.isLayerVisible(w.layerID),
                       let (a, b) = graph.wallEndpoints(id) {
                        wSet.append((w, a, b))
                    }
                default:
                    break
                }
            }
            nearbyVertices = vSet
            nearbyWalls = wSet
        } else {
            nearbyVertices = graph.vertices.values.filter { !ignoringVertexIDs.contains($0.id) }
            nearbyWalls = graph.walls.values.compactMap { w in
                guard !ignoringWallIDs.contains(w.id),
                      graph.isLayerVisible(w.layerID),
                      let (a, b) = graph.wallEndpoints(w.id) else { return nil }
                return (w, a, b)
            }
        }

        // 1. Endpoint snap (highest priority).
        if options.enableEndpoint {
            var best: (Vertex, Double)?
            for vertex in nearbyVertices {
                let d = vertex.position.distance(to: rawPoint)
                if d <= radius && (best == nil || d < best!.1) {
                    best = (vertex, d)
                }
            }
            if let (vertex, _) = best {
                return SnapResult(point: vertex.position, kind: .endpoint, snappedEntityID: vertex.id)
            }
        }

        // 2. Intersection snap (between nearby walls or their extensions).
        if options.enableIntersection && nearbyWalls.count >= 2 {
            var bestHit: (Vec2, Double, [SnapGuideLine])?
            for i in 0..<nearbyWalls.count {
                let (_, a1, a2) = nearbyWalls[i]
                for j in (i + 1)..<nearbyWalls.count {
                    let (_, b1, b2) = nearbyWalls[j]
                    guard let hit = GeometryMath.lineIntersection(a1: a1, a2: a2, b1: b1, b2: b2) else {
                        continue
                    }
                    let d = hit.point.distance(to: rawPoint)
                    guard d <= radius else { continue }
                    // Require intersection to be either on segments or reasonable extension.
                    let extA = (hit.t < 0 ? a1.distance(to: hit.point) : (hit.t > 1 ? a2.distance(to: hit.point) : 0))
                    let extB = (hit.u < 0 ? b1.distance(to: hit.point) : (hit.u > 1 ? b2.distance(to: hit.point) : 0))
                    guard extA <= 5.0 && extB <= 5.0 else { continue }

                    if bestHit == nil || d < bestHit!.1 {
                        var guides: [SnapGuideLine] = []
                        if extA > 1e-4 {
                            let fromA = hit.t < 0 ? a1 : a2
                            guides.append(SnapGuideLine(start: fromA, end: hit.point))
                        }
                        if extB > 1e-4 {
                            let fromB = hit.u < 0 ? b1 : b2
                            guides.append(SnapGuideLine(start: fromB, end: hit.point))
                        }
                        bestHit = (hit.point, d, guides)
                    }
                }
            }
            if let (pt, _, guides) = bestHit {
                return SnapResult(point: pt, kind: .intersection, guideLines: guides)
            }
        }

        // 3. Midpoint snap.
        if options.enableMidpoint {
            var best: (Vec2, UUID, Double)?
            for (wall, a, b) in nearbyWalls {
                let mid = a.midpoint(to: b)
                let d = mid.distance(to: rawPoint)
                if d <= radius && (best == nil || d < best!.2) {
                    best = (mid, wall.id, d)
                }
            }
            if let (mid, wallID, _) = best {
                return SnapResult(point: mid, kind: .midpoint, snappedEntityID: wallID)
            }
        }

        // 4. Perpendicular snap from `anchorPoint` onto an existing wall segment.
        if options.enablePerpendicular, let anchor = anchorPoint {
            var best: (Vec2, UUID, Double)?
            for (wall, a, b) in nearbyWalls {
                let proj = GeometryMath.project(point: anchor, ontoSegmentStart: a, end: b)
                guard proj.t >= 0.0 && proj.t <= 1.0 else { continue }
                let foot = proj.closestPoint
                let d = foot.distance(to: rawPoint)
                if d <= radius && foot.distance(to: anchor) > 1e-4 && (best == nil || d < best!.2) {
                    best = (foot, wall.id, d)
                }
            }
            if let (foot, wallID, _) = best {
                return SnapResult(
                    point: foot,
                    kind: .perpendicular,
                    guideLines: [SnapGuideLine(start: anchor, end: foot)],
                    snappedEntityID: wallID
                )
            }
        }

        // 5. Extension line snap (aligned with infinite line of an existing wall).
        if options.enableExtension {
            var best: (Vec2, SnapGuideLine, UUID, Double)?
            for (wall, a, b) in nearbyWalls {
                let proj = GeometryMath.project(point: rawPoint, ontoSegmentStart: a, end: b)
                let linePoint = a + (b - a) * proj.unclampedT
                let perpDist = rawPoint.distance(to: linePoint)
                guard perpDist <= radius else { continue }

                let anchorEnd = proj.unclampedT < 0 ? a : b
                let extDist = anchorEnd.distance(to: linePoint)
                // Only treat as extension when outside or on segment within reasonable range.
                guard extDist <= 10.0 else { continue }

                if best == nil || perpDist < best!.3 {
                    let guide = SnapGuideLine(start: anchorEnd, end: linePoint)
                    best = (linePoint, guide, wall.id, perpDist)
                }
            }
            if let (pt, guide, wallID, _) = best {
                return SnapResult(
                    point: pt,
                    kind: .extensionLine,
                    guideLines: [guide],
                    snappedEntityID: wallID
                )
            }
        }

        // 6. Angle Lock (15° / 45° / 90°) relative to `anchorPoint`.
        if options.enableAngleLock, let anchor = anchorPoint, options.angleLockIncrementDegrees > 0 {
            let delta = rawPoint - anchor
            let len = delta.length
            if len > 1e-4 {
                let rawAngleDeg = delta.angle * 180.0 / .pi
                let step = options.angleLockIncrementDegrees
                let nearestStepDeg = (rawAngleDeg / step).rounded() * step
                let angularDiff = abs(rawAngleDeg - nearestStepDeg)

                if angularDiff <= options.angleLockToleranceDegrees {
                    let lockedRad = nearestStepDeg * .pi / 180.0
                    let dir = Vec2.unit(angleRadians: lockedRad)
                    var snappedLen = len
                    if options.enableGrid && options.gridSpacing > 0 {
                        snappedLen = (len / options.gridSpacing).rounded() * options.gridSpacing
                    }
                    let lockedPoint = anchor + dir * snappedLen
                    return SnapResult(
                        point: lockedPoint,
                        kind: .angleLock,
                        guideLines: [SnapGuideLine(start: anchor, end: lockedPoint)]
                    )
                }
            }
        }

        // 7. Grid snap fallback.
        if options.enableGrid && options.gridSpacing > 0 {
            let g = options.gridSpacing
            let gx = (rawPoint.x / g).rounded() * g
            let gy = (rawPoint.y / g).rounded() * g
            return SnapResult(point: Vec2(gx, gy), kind: .grid)
        }

        return SnapResult(point: rawPoint, kind: .none)
    }
}

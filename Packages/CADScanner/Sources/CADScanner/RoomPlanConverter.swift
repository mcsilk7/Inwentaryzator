import Foundation
import CADCore

/// Multi-stage geometric pipeline converting noisy 3D RoomPlan captures into a clean, closed 2D `CADGraph`.
///
/// Pipeline stages:
/// 1. 3D -> 2D projection onto the horizontal XZ floor plane.
/// 2. Dominant orientation (Manhattan) alignment using a length-weighted angle histogram (±4° threshold).
/// 3. Merging parallel walls of adjacent rooms into a single partition wall with computed thickness.
/// 4. Merging collinear wall segments and snapping corners closed (10-15 cm tolerance).
/// 5. Mapping 3D doors/windows/openings onto `Opening` and 3D objects onto `Symbol`, then detecting rooms.
public enum RoomPlanConverter {
    public struct Options: Sendable, Hashable {
        /// Maximum angular deviation in degrees from the dominant Manhattan axes to straighten walls.
        public var manhattanThresholdDegrees: Double
        /// Maximum corner gap/overshoot distance in meters for snapping wall endpoints closed.
        public var cornerSnapTolerance: Double
        /// Maximum perpendicular gap in meters between collinear segments to merge.
        public var collinearLateralTolerance: Double
        /// Maximum longitudinal gap in meters between collinear segments to merge.
        public var collinearGapTolerance: Double
        /// Perpendicular separation range (meters) to merge opposite parallel walls from adjacent rooms.
        public var minPartitionSeparation: Double
        public var maxPartitionSeparation: Double
        /// Minimum longitudinal overlap in meters required to merge adjacent parallel walls.
        public var minPartitionOverlap: Double
        /// Maximum distance in meters from an opening's 2D center to its host wall.
        public var maxOpeningAttachDistance: Double
        /// Default wall thickness when RoomPlan provides near-zero thickness.
        public var defaultWallThickness: Double

        public init(
            manhattanThresholdDegrees: Double = 4.0,
            cornerSnapTolerance: Double = 0.22,
            collinearLateralTolerance: Double = 0.12,
            collinearGapTolerance: Double = 0.30,
            minPartitionSeparation: Double = 0.04,
            maxPartitionSeparation: Double = 0.45,
            minPartitionOverlap: Double = 0.30,
            maxOpeningAttachDistance: Double = 0.60,
            defaultWallThickness: Double = 0.15
        ) {
            self.manhattanThresholdDegrees = manhattanThresholdDegrees
            self.cornerSnapTolerance = cornerSnapTolerance
            self.collinearLateralTolerance = collinearLateralTolerance
            self.collinearGapTolerance = collinearGapTolerance
            self.minPartitionSeparation = minPartitionSeparation
            self.maxPartitionSeparation = maxPartitionSeparation
            self.minPartitionOverlap = minPartitionOverlap
            self.maxOpeningAttachDistance = maxOpeningAttachDistance
            self.defaultWallThickness = defaultWallThickness
        }
    }

    private struct WorkingSegment {
        var start: Vec2
        var end: Vec2
        var thickness: Double
        var height: Double
        var roomIndex: Int

        var length: Double { start.distance(to: end) }
        var direction: Vec2 { (end - start).normalized }
        var midpoint: Vec2 { start.midpoint(to: end) }
        var angle: Double { (end - start).angle }
    }

    /// Runs the full 5-stage RoomPlan cleanup pipeline and returns a ready-to-edit `CADGraph`.
    public static func convert(
        structure: RawCapturedStructure,
        options: Options = Options()
    ) -> CADGraph {
        let wallSurfaces = structure.surfaces.filter { $0.category == .wall }
        let openingSurfaces = structure.surfaces.filter { $0.category != .wall }

        // Estimate floor Y elevation from lowest wall bottom edge.
        let floorY = wallSurfaces
            .map { $0.transform.translation.y - $0.dimensions.y * 0.5 }
            .min() ?? 0.0

        // STAGE 1: Project 3D wall surfaces onto 2D XZ plane.
        var segments: [WorkingSegment] = wallSurfaces.compactMap { surface in
            let halfW = surface.dimensions.x * 0.5
            guard halfW > 0.02 else { return nil }
            let s3D = surface.transform.transformPoint(ScanPoint3D(x: -halfW, y: 0, z: 0))
            let e3D = surface.transform.transformPoint(ScanPoint3D(x: halfW, y: 0, z: 0))
            let s2D = s3D.projectedXZ()
            let e2D = e3D.projectedXZ()
            guard s2D.distance(to: e2D) > 0.04 else { return nil }
            let thickness = surface.dimensions.z > 0.06 ? surface.dimensions.z : options.defaultWallThickness
            return WorkingSegment(
                start: s2D,
                end: e2D,
                thickness: thickness,
                height: max(surface.dimensions.y, 1.0),
                roomIndex: surface.roomIndex
            )
        }

        guard !segments.isEmpty else {
            return CADGraph()
        }

        // STAGE 2: Manhattan / Dominant Orientation Alignment using length-weighted histogram.
        let dominantAngle = estimateDominantOrientation(segments: segments)
        segments = alignSegmentsToManhattan(
            segments: segments,
            dominantAngle: dominantAngle,
            thresholdDegrees: options.manhattanThresholdDegrees
        )

        // STAGE 3: Merge parallel walls of adjacent rooms into a single partition wall with computed thickness.
        segments = mergeAdjacentParallelWalls(segments: segments, options: options)

        // STAGE 4a: Merge collinear overlapping/touching wall runs.
        segments = mergeCollinearSegments(segments: segments, options: options)

        // STAGE 4b: Snap wall corners cleanly closed (10-15 cm tolerance) via line intersections.
        segments = snapCorners(segments: segments, maxSnapDistance: options.cornerSnapTolerance)

        // Build planar `CADGraph` and detect enclosed rooms.
        var graph = CADGraph()
        for seg in segments where seg.length > 0.05 {
            _ = graph.addWall(
                from: seg.start,
                to: seg.end,
                thickness: seg.thickness,
                height: seg.height,
                isLoadBearing: seg.thickness >= 0.22,
                layerID: Layer.defaultWallsID,
                materialName: seg.thickness >= 0.22 ? "Concrete" : "Drywall",
                mergeTolerance: 0.03,
                splitIntersections: true
            )
        }
        graph.rebuildRooms()

        // STAGE 5a: Attach openings (doors, windows, archways) to nearest walls in final graph.
        for opSurface in openingSurfaces {
            let center3D = opSurface.transform.translation
            let center2D = center3D.projectedXZ()
            let opWidth = max(opSurface.dimensions.x, 0.2)
            let opHeight = max(opSurface.dimensions.y, 0.2)
            let bottomY = center3D.y - opHeight * 0.5
            let sillHeight = max(0.0, bottomY - floorY)

            var bestWallID: UUID?
            var bestProj: GeometryMath.SegmentProjection?

            for wallID in graph.walls.keys {
                guard let (a, b) = graph.wallEndpoints(wallID) else { continue }
                let proj = GeometryMath.project(point: center2D, ontoSegmentStart: a, end: b)
                if proj.distance <= options.maxOpeningAttachDistance {
                    if bestProj == nil || proj.distance < bestProj!.distance {
                        bestProj = proj
                        bestWallID = wallID
                    }
                }
            }

            guard let hostWallID = bestWallID, let proj = bestProj else { continue }
            let wallLen = graph.wallLength(hostWallID)
            let halfW = opWidth * 0.5
            let rawOffset = proj.t * wallLen
            let clampedOffset = wallLen > opWidth ? min(max(rawOffset, halfW), wallLen - halfW) : wallLen * 0.5

            let kind: Opening.Kind
            switch opSurface.category {
            case .door:
                kind = opWidth >= 1.45 ? .doubleDoor : .singleDoor
            case .window:
                kind = sillHeight <= 0.15 ? .floorToCeilingWindow : .window
            case .opening:
                kind = .archway
            case .wall:
                continue
            }

            let opening = Opening(
                id: opSurface.id,
                wallID: hostWallID,
                kind: kind,
                offsetFromStart: clampedOffset,
                width: opWidth,
                height: opHeight,
                sillHeight: sillHeight
            )
            graph.openings[opening.id] = opening
        }

        // STAGE 5b: Map RoomPlan 3D objects to 2D architectural/furniture `Symbol`s.
        for obj in structure.objects {
            guard let symbolKind = mapObjectCategory(obj.category) else { continue }
            let pos2D = obj.transform.translation.projectedXZ()
            let size2D = Vec2(max(obj.dimensions.x, 0.2), max(obj.dimensions.z, 0.2))
            let symbol = Symbol(
                id: obj.id,
                kind: symbolKind,
                position: pos2D,
                rotationRadians: obj.transform.yawRadians2D,
                size: size2D
            )
            graph.symbols[symbol.id] = symbol
        }

        return graph
    }

    // MARK: - Stage 2: Dominant Orientation Histogram

    /// Estimates the dominant floorplan axis in `[0, pi/2)` using a length-weighted circular histogram.
    private static func estimateDominantOrientation(segments: [WorkingSegment]) -> Double {
        let binCount = 180 // 0.5 degree resolution over [0, 90) degrees
        var bins = Array(repeating: 0.0, count: binCount)
        let quarterPi = Double.pi * 0.5

        for seg in segments {
            let len = seg.length
            guard len > 0.05 else { continue }
            var modAngle = seg.angle.truncatingRemainder(dividingBy: quarterPi)
            if modAngle < 0 { modAngle += quarterPi }
            let binIdx = Int((modAngle / quarterPi) * Double(binCount)) % binCount
            bins[binIdx] += len
        }

        // Smooth circularly with a Gaussian kernel (sigma = 2.0 deg = 4 bins) to merge +/- 3 deg scan jitter.
        var smoothed = Array(repeating: 0.0, count: binCount)
        let sigmaBins = 4.0
        let radiusBins = 8
        for i in 0..<binCount {
            var acc = 0.0
            for d in -radiusBins...radiusBins {
                let weight = exp(-0.5 * Double(d * d) / (sigmaBins * sigmaBins))
                let idx = (i + d + binCount) % binCount
                acc += bins[idx] * weight
            }
            smoothed[i] = acc
        }

        guard let bestBin = smoothed.indices.max(by: { smoothed[$0] < smoothed[$1] }),
              smoothed[bestBin] > 0 else {
            return 0.0
        }

        // Refine angle around winning bin via circular weighted average of walls within +/- 6 deg.
        let approxAngle = (Double(bestBin) + 0.5) / Double(binCount) * quarterPi
        let windowRad = 6.0 * .pi / 180.0
        var sumCos = 0.0
        var sumSin = 0.0

        for seg in segments {
            let len = seg.length
            var modAngle = seg.angle.truncatingRemainder(dividingBy: quarterPi)
            if modAngle < 0 { modAngle += quarterPi }
            let diff = shortestCircularDelta(modAngle, approxAngle, period: quarterPi)
            if abs(diff) <= windowRad {
                let scaled = modAngle * 4.0 // map [0, pi/2) -> [0, 2*pi)
                sumCos += cos(scaled) * len
                sumSin += sin(scaled) * len
            }
        }

        if hypot(sumCos, sumSin) > 1e-6 {
            var refined = atan2(sumSin, sumCos) / 4.0
            if refined < 0 { refined += quarterPi }
            return refined
        }
        return approxAngle
    }

    private static func alignSegmentsToManhattan(
        segments: [WorkingSegment],
        dominantAngle: Double,
        thresholdDegrees: Double
    ) -> [WorkingSegment] {
        let thresholdRad = thresholdDegrees * .pi / 180.0
        let quarterPi = Double.pi * 0.5

        return segments.map { seg in
            let rawAngle = GeometryMath.normalizeAnglePositive(seg.angle)
            let k = ((rawAngle - dominantAngle) / quarterPi).rounded()
            let snappedAngle = dominantAngle + k * quarterPi
            let delta = shortestCircularDelta(rawAngle, snappedAngle, period: 2.0 * .pi)

            guard abs(delta) <= thresholdRad else { return seg }

            let halfLen = seg.length * 0.5
            let mid = seg.midpoint
            let dir = Vec2.unit(angleRadians: snappedAngle)
            var updated = seg
            updated.start = mid - dir * halfLen
            updated.end = mid + dir * halfLen
            return updated
        }
    }

    // MARK: - Stage 3: Merge Adjacent Parallel Partition Walls

    private static func mergeAdjacentParallelWalls(
        segments: [WorkingSegment],
        options: Options
    ) -> [WorkingSegment] {
        var result = segments
        let angleTolSin = sin(3.0 * .pi / 180.0)
        var mergedSomething = true

        while mergedSomething {
            mergedSomething = false
            outer: for i in 0..<result.count {
                for j in (i + 1)..<result.count {
                    let a = result[i]
                    let b = result[j]

                    // Check parallel directions.
                    guard abs(a.direction.cross(b.direction)) <= angleTolSin else { continue }

                    let axis = a.direction
                    let normal = axis.perpendicularCCW
                    let origin = a.start

                    // Perpendicular separation between infinite lines of A and B.
                    let perpOffsetB = (b.start - origin).dot(normal)
                    let separation = abs(perpOffsetB)
                    guard separation >= options.minPartitionSeparation,
                          separation <= options.maxPartitionSeparation else {
                        continue
                    }

                    // Project both segments onto shared axis.
                    let a0 = 0.0
                    let a1 = a.length
                    let bProj0 = (b.start - origin).dot(axis)
                    let bProj1 = (b.end - origin).dot(axis)
                    let bMin = min(bProj0, bProj1)
                    let bMax = max(bProj0, bProj1)

                    let overlapStart = max(a0, bMin)
                    let overlapEnd = min(a1, bMax)
                    let overlapLen = overlapEnd - overlapStart
                    guard overlapLen >= options.minPartitionOverlap else { continue }

                    // Merge into a single partition wall centered halfway between A and B,
                    // with computed thickness equal to the distance between outer faces.
                    let centerNormalOffset = perpOffsetB * 0.5
                    let computedThickness = min(max(separation, max(a.thickness, b.thickness)), 0.50)
                    let mergedStart = origin + axis * min(a0, bMin) + normal * centerNormalOffset
                    let mergedEnd = origin + axis * max(a1, bMax) + normal * centerNormalOffset

                    let merged = WorkingSegment(
                        start: mergedStart,
                        end: mergedEnd,
                        thickness: computedThickness,
                        height: max(a.height, b.height),
                        roomIndex: min(a.roomIndex, b.roomIndex)
                    )

                    result.remove(at: j)
                    result[i] = merged
                    mergedSomething = true
                    break outer
                }
            }
        }

        return result
    }

    // MARK: - Stage 4a: Merge Collinear Segments

    private static func mergeCollinearSegments(
        segments: [WorkingSegment],
        options: Options
    ) -> [WorkingSegment] {
        var result = segments
        let angleTolSin = sin(3.0 * .pi / 180.0)
        var mergedSomething = true

        while mergedSomething {
            mergedSomething = false
            outer: for i in 0..<result.count {
                for j in (i + 1)..<result.count {
                    let a = result[i]
                    let b = result[j]
                    guard abs(a.direction.cross(b.direction)) <= angleTolSin else { continue }

                    let axis = a.direction
                    let normal = axis.perpendicularCCW
                    let origin = a.start

                    let lateralB = abs((b.midpoint - origin).dot(normal))
                    guard lateralB <= options.collinearLateralTolerance else { continue }

                    let a0 = 0.0
                    let a1 = a.length
                    let b0 = (b.start - origin).dot(axis)
                    let b1 = (b.end - origin).dot(axis)
                    let bMin = min(b0, b1)
                    let bMax = max(b0, b1)

                    // Check overlap or longitudinal gap within tolerance.
                    let gap = max(a0, bMin) - min(a1, bMax)
                    guard gap <= options.collinearGapTolerance else { continue }

                    let totalWeight = a.length + b.length
                    let avgNormalOffset = ((b.midpoint - origin).dot(normal) * b.length) / max(totalWeight, 1e-6)
                    let newMin = min(a0, bMin)
                    let newMax = max(a1, bMax)

                    let merged = WorkingSegment(
                        start: origin + axis * newMin + normal * avgNormalOffset,
                        end: origin + axis * newMax + normal * avgNormalOffset,
                        thickness: max(a.thickness, b.thickness),
                        height: max(a.height, b.height),
                        roomIndex: min(a.roomIndex, b.roomIndex)
                    )

                    result.remove(at: j)
                    result[i] = merged
                    mergedSomething = true
                    break outer
                }
            }
        }

        return result
    }

    // MARK: - Stage 4b: Corner Snapping & T-Junction Closure

    private static func snapCorners(
        segments: [WorkingSegment],
        maxSnapDistance: Double
    ) -> [WorkingSegment] {
        guard segments.count >= 2, maxSnapDistance > 0 else { return segments }

        struct EndRef {
            let segIdx: Int
            let isStart: Bool
            let point: Vec2
        }

        var updated = segments
        let sinTol = sin(3.0 * .pi / 180.0)

        // First: extend free endpoints that nearly touch the interior of another wall (T-junction closure).
        for i in 0..<updated.count {
            for isStart in [true, false] {
                let pt = isStart ? updated[i].start : updated[i].end
                var bestHit: (Vec2, Double)?
                for j in 0..<updated.count where j != i {
                    let proj = GeometryMath.project(point: pt, ontoSegmentStart: updated[j].start, end: updated[j].end)
                    guard proj.distance <= maxSnapDistance else { continue }
                    // Intersect infinite lines if non-parallel for exact orthogonal closure.
                    let target: Vec2
                    if abs(updated[i].direction.cross(updated[j].direction)) > sinTol,
                       let hit = GeometryMath.lineIntersection(
                           a1: updated[i].start, a2: updated[i].end,
                           b1: updated[j].start, b2: updated[j].end
                       ),
                       hit.point.distance(to: pt) <= maxSnapDistance * 1.5
                    {
                        target = hit.point
                    } else {
                        target = proj.closestPoint
                    }
                    let d = target.distance(to: pt)
                    if bestHit == nil || d < bestHit!.1 {
                        bestHit = (target, d)
                    }
                }
                if let (snapPt, _) = bestHit {
                    if isStart {
                        updated[i].start = snapPt
                    } else {
                        updated[i].end = snapPt
                    }
                }
            }
        }

        // Second: cluster remaining close endpoints (L-corners & multi-way corners) via Union-Find.
        var refs: [EndRef] = []
        refs.reserveCapacity(updated.count * 2)
        for (idx, seg) in updated.enumerated() {
            refs.append(EndRef(segIdx: idx, isStart: true, point: seg.start))
            refs.append(EndRef(segIdx: idx, isStart: false, point: seg.end))
        }

        var parent = Array(0..<refs.count)
        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { r = parent[r] }
            var c = x
            while parent[c] != r {
                let n = parent[c]
                parent[c] = r
                c = n
            }
            return r
        }
        func unite(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        for i in 0..<refs.count {
            for j in (i + 1)..<refs.count where refs[i].segIdx != refs[j].segIdx {
                if refs[i].point.distance(to: refs[j].point) <= maxSnapDistance {
                    unite(i, j)
                }
            }
        }

        var clusters: [Int: [EndRef]] = [:]
        for i in 0..<refs.count {
            clusters[find(i), default: []].append(refs[i])
        }

        for cluster in clusters.values where cluster.count >= 2 {
            let target: Vec2
            if cluster.count == 2 {
                let sA = updated[cluster[0].segIdx]
                let sB = updated[cluster[1].segIdx]
                if abs(sA.direction.cross(sB.direction)) > sinTol,
                   let hit = GeometryMath.lineIntersection(a1: sA.start, a2: sA.end, b1: sB.start, b2: sB.end),
                   hit.point.distance(to: cluster[0].point) <= maxSnapDistance * 1.5,
                   hit.point.distance(to: cluster[1].point) <= maxSnapDistance * 1.5
                {
                    target = hit.point
                } else {
                    target = cluster[0].point.midpoint(to: cluster[1].point)
                }
            } else {
                target = cluster.reduce(Vec2.zero) { $0 + $1.point } / Double(cluster.count)
            }

            for ref in cluster {
                if ref.isStart {
                    updated[ref.segIdx].start = target
                } else {
                    updated[ref.segIdx].end = target
                }
            }
        }

        return updated
    }

    // MARK: - Helpers

    private static func shortestCircularDelta(_ a: Double, _ b: Double, period: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: period)
        if d > period * 0.5 { d -= period }
        if d < -period * 0.5 { d += period }
        return d
    }

    private static func mapObjectCategory(_ category: RawCapturedObject.Category) -> Symbol.Kind? {
        switch category {
        case .bed: return .bed
        case .sofa: return .sofa
        case .table: return .table
        case .chair: return .chair
        case .storage: return .cabinet
        case .refrigerator: return .refrigerator
        case .stove, .oven: return .stove
        case .washerDryer, .dishwasher: return .washer
        case .bathtub: return .bathtub
        case .toilet: return .toilet
        case .sink: return .sink
        case .fireplace, .television, .unknown: return nil
        }
    }
}

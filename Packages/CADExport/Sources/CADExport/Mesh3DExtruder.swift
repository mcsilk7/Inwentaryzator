import Foundation
import CADCore

/// Platform-independent 3D indexed triangle mesh ready for `ModelIO` (USDZ) and `RealityKit`.
public struct ExtrudedSubmesh3D: Sendable, Hashable {
    public var name: String
    public var positions: [SIMD3<Float>]
    public var normals: [SIMD3<Float>]
    public var indices: [UInt32]

    public init(
        name: String,
        positions: [SIMD3<Float>] = [],
        normals: [SIMD3<Float>] = [],
        indices: [UInt32] = []
    ) {
        self.name = name
        self.positions = positions
        self.normals = normals
        self.indices = indices
    }
}

/// Complete 3D building geometry extruded from a 2D `CADGraph` (floors + walls with real door/window cutouts).
public struct ExtrudedModel3D: Sendable, Hashable {
    public var floorMesh: ExtrudedSubmesh3D
    public var wallMesh: ExtrudedSubmesh3D
    public var center3D: SIMD3<Float>

    public init(floorMesh: ExtrudedSubmesh3D, wallMesh: ExtrudedSubmesh3D, center3D: SIMD3<Float>) {
        self.floorMesh = floorMesh
        self.wallMesh = wallMesh
        self.center3D = center3D
    }
}

/// Extrudes a 2D `CADGraph` into watertight 3D floor slabs and walls with exact door/window cutouts
/// (solid piers, window sill walls below openings, and header lintels above openings).
public enum Mesh3DExtruder {
    /// Converts 2D floorplan `(x, y)` (meters, +Y north) to Y-up 3D `(x, elevation, -y)`.
    private static func to3D(_ p: Vec2, y elevation: Double) -> SIMD3<Float> {
        SIMD3<Float>(Float(p.x), Float(elevation), Float(-p.y))
    }

    public static func extrude(graph: CADGraph, floorSlabThickness: Double = 0.05) -> ExtrudedModel3D {
        var floorMesh = ExtrudedSubmesh3D(name: "Floors")
        var wallMesh = ExtrudedSubmesh3D(name: "Walls")

        // 1. Extrude closed rooms into horizontal floor slabs at y = 0.
        for room in graph.rooms.values where graph.isLayerVisible(room.layerID) {
            let pts = room.boundaryPoints
            for tri in room.triangles {
                guard tri.i0 < pts.count, tri.i1 < pts.count, tri.i2 < pts.count else { continue }
                let a = to3D(pts[tri.i0], y: 0.0)
                let b = to3D(pts[tri.i1], y: 0.0)
                let c = to3D(pts[tri.i2], y: 0.0)
                // In 2D (x, y) CCW maps to 3D (x, 0, -y) which is CW from +Y, so emit (a, c, b) for +Y normal.
                appendTriangle(a, c, b, normal: SIMD3<Float>(0, 1, 0), into: &floorMesh)
            }
        }

        // 2. Extrude walls with real 3D cutouts for doors and windows.
        for wall in graph.walls.values where graph.isLayerVisible(wall.layerID) {
            guard let (wStart, wEnd) = graph.wallEndpoints(wall.id) else { continue }
            let wallLen = wStart.distance(to: wEnd)
            guard wallLen > 1e-4 else { continue }

            let dir = (wEnd - wStart).normalized
            let halfT = wall.thickness * 0.5
            let leftN = dir.perpendicularCCW
            let h = max(wall.height, 0.5)
            let openings = graph.openings(onWall: wall.id)

            // 2a. Full-height solid wall piers between openings.
            let solidIntervals = WallMiterSolver.solidWallIntervals(wallLength: wallLen, openings: openings)
            for (s0, s1) in solidIntervals where (s1 - s0) > 1e-4 {
                appendWallBox(
                    origin: wStart,
                    dir: dir,
                    leftNormal: leftN,
                    halfThickness: halfT,
                    alongStart: s0,
                    alongEnd: s1,
                    yBottom: 0.0,
                    yTop: h,
                    into: &wallMesh
                )
            }

            // 2b. Sill walls below openings and header lintels above openings.
            for op in openings {
                let s0 = max(0.0, op.offsetFromStart - op.width * 0.5)
                let s1 = min(wallLen, op.offsetFromStart + op.width * 0.5)
                guard (s1 - s0) > 1e-4 else { continue }

                let sillTop = min(max(op.sillHeight, 0.0), h)
                let headerBottom = min(max(op.sillHeight + op.height, sillTop), h)

                if sillTop > 0.02 {
                    appendWallBox(
                        origin: wStart,
                        dir: dir,
                        leftNormal: leftN,
                        halfThickness: halfT,
                        alongStart: s0,
                        alongEnd: s1,
                        yBottom: 0.0,
                        yTop: sillTop,
                        into: &wallMesh
                    )
                }

                if h - headerBottom > 0.02 {
                    appendWallBox(
                        origin: wStart,
                        dir: dir,
                        leftNormal: leftN,
                        halfThickness: halfT,
                        alongStart: s0,
                        alongEnd: s1,
                        yBottom: headerBottom,
                        yTop: h,
                        into: &wallMesh
                    )
                }
            }
        }

        let bounds = graph.boundingBox() ?? Rect2D.zero
        let center3D = to3D(bounds.center, y: 1.2)
        _ = floorSlabThickness
        return ExtrudedModel3D(floorMesh: floorMesh, wallMesh: wallMesh, center3D: center3D)
    }

    // MARK: - Box & Quad Primitives

    private static func appendWallBox(
        origin: Vec2,
        dir: Vec2,
        leftNormal: Vec2,
        halfThickness: Double,
        alongStart: Double,
        alongEnd: Double,
        yBottom: Double,
        yTop: Double,
        into mesh: inout ExtrudedSubmesh3D
    ) {
        let p0 = origin + dir * alongStart
        let p1 = origin + dir * alongEnd

        let bl0 = to3D(p0 + leftNormal * halfThickness, y: yBottom)
        let br0 = to3D(p0 - leftNormal * halfThickness, y: yBottom)
        let bl1 = to3D(p1 + leftNormal * halfThickness, y: yBottom)
        let br1 = to3D(p1 - leftNormal * halfThickness, y: yBottom)

        let tl0 = to3D(p0 + leftNormal * halfThickness, y: yTop)
        let tr0 = to3D(p0 - leftNormal * halfThickness, y: yTop)
        let tl1 = to3D(p1 + leftNormal * halfThickness, y: yTop)
        let tr1 = to3D(p1 - leftNormal * halfThickness, y: yTop)

        let nLeft = SIMD3<Float>(Float(leftNormal.x), 0, Float(-leftNormal.y))
        let nRight = -nLeft
        let nStart = SIMD3<Float>(Float(-dir.x), 0, Float(dir.y))
        let nEnd = -nStart
        let nUp = SIMD3<Float>(0, 1, 0)
        let nDown = SIMD3<Float>(0, -1, 0)

        // 6 faces of the extruded box with consistent outward CCW winding.
        appendQuad(bl0, bl1, tl1, tl0, normal: nLeft, into: &mesh)
        appendQuad(br1, br0, tr0, tr1, normal: nRight, into: &mesh)
        appendQuad(br0, bl0, tl0, tr0, normal: nStart, into: &mesh)
        appendQuad(bl1, br1, tr1, tl1, normal: nEnd, into: &mesh)
        appendQuad(tl0, tl1, tr1, tr0, normal: nUp, into: &mesh)
        appendQuad(br0, br1, bl1, bl0, normal: nDown, into: &mesh)
    }

    private static func appendQuad(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        _ d: SIMD3<Float>,
        normal: SIMD3<Float>,
        into mesh: inout ExtrudedSubmesh3D
    ) {
        let base = UInt32(mesh.positions.count)
        mesh.positions.append(contentsOf: [a, b, c, d])
        mesh.normals.append(contentsOf: [normal, normal, normal, normal])
        mesh.indices.append(contentsOf: [base, base + 1, base + 2, base, base + 2, base + 3])
    }

    private static func appendTriangle(
        _ a: SIMD3<Float>,
        _ b: SIMD3<Float>,
        _ c: SIMD3<Float>,
        normal: SIMD3<Float>,
        into mesh: inout ExtrudedSubmesh3D
    ) {
        let base = UInt32(mesh.positions.count)
        mesh.positions.append(contentsOf: [a, b, c])
        mesh.normals.append(contentsOf: [normal, normal, normal])
        mesh.indices.append(contentsOf: [base, base + 1, base + 2])
    }
}

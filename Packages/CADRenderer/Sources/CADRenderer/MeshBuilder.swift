import Foundation
import CADCore

/// GPU-ready vertex for solid filled triangles (room floors, mitered walls).
/// Conversion from `Double` (`CADCore`) to `Float` happens exclusively here.
public struct GPUFillVertex: Sendable, Hashable {
    public var position: SIMD2<Float>
    public var color: SIMD4<Float>

    public init(position: SIMD2<Float>, color: SIMD4<Float>) {
        self.position = position
        self.color = color
    }
}

/// GPU-ready vertex for screen-space expanded anti-aliased line quads with analytical dash support.
public struct GPULineVertex: Sendable, Hashable {
    public var p0: SIMD2<Float>
    public var p1: SIMD2<Float>
    /// `x`: side (`-1` or `+1`), `y`: along (`0` for start, `1` for end).
    public var corner: SIMD2<Float>
    /// Line thickness in screen points.
    public var thicknessPoints: Float
    /// Dash length in screen points (`0` for solid line).
    public var dashPoints: Float
    /// Gap length in screen points (`0` for solid line).
    public var gapPoints: Float
    public var padding: Float
    public var color: SIMD4<Float>

    public init(
        p0: SIMD2<Float>,
        p1: SIMD2<Float>,
        corner: SIMD2<Float>,
        thicknessPoints: Float,
        dashPoints: Float,
        gapPoints: Float,
        color: SIMD4<Float>
    ) {
        self.p0 = p0
        self.p1 = p1
        self.corner = corner
        self.thicknessPoints = thicknessPoints
        self.dashPoints = dashPoints
        self.gapPoints = gapPoints
        self.padding = 0
        self.color = color
    }
}

/// World-space text label scheduled for GPU font-atlas rendering.
public struct GPULabelItem: Sendable, Hashable {
    public var worldPosition: Vec2
    public var text: String
    public var fontSizePoints: Float
    public var color: SIMD4<Float>
    public var centered: Bool

    public init(
        worldPosition: Vec2,
        text: String,
        fontSizePoints: Float,
        color: SIMD4<Float>,
        centered: Bool = true
    ) {
        self.worldPosition = worldPosition
        self.text = text
        self.fontSizePoints = fontSizePoints
        self.color = color
        self.centered = centered
    }
}

/// Live drawing overlay state (preview wall + active snap glyph + guide lines).
public struct DrawingPreviewState: Sendable, Hashable {
    public var startPoint: Vec2?
    public var currentSnap: SnapResult?
    public var previewThickness: Double
    public var selectedWallID: UUID?
    public var selectedVertexID: UUID?
    public var selectedSymbolID: UUID?
    public var selectedPhotoPinID: UUID?

    public init(
        startPoint: Vec2? = nil,
        currentSnap: SnapResult? = nil,
        previewThickness: Double = 0.15,
        selectedWallID: UUID? = nil,
        selectedVertexID: UUID? = nil,
        selectedSymbolID: UUID? = nil,
        selectedPhotoPinID: UUID? = nil
    ) {
        self.startPoint = startPoint
        self.currentSnap = currentSnap
        self.previewThickness = previewThickness
        self.selectedWallID = selectedWallID
        self.selectedVertexID = selectedVertexID
        self.selectedSymbolID = selectedSymbolID
        self.selectedPhotoPinID = selectedPhotoPinID
    }
}

/// Complete GPU render batch built from a `CADGraph` and `Camera2D`.
public struct CADRenderBatch: Sendable {
    public var fillVertices: [GPUFillVertex]
    public var lineVertices: [GPULineVertex]
    public var labels: [GPULabelItem]

    public init(
        fillVertices: [GPUFillVertex] = [],
        lineVertices: [GPULineVertex] = [],
        labels: [GPULabelItem] = []
    ) {
        self.fillVertices = fillVertices
        self.lineVertices = lineVertices
        self.labels = labels
    }
}

/// Builds Metal vertex buffers from double-precision `CADGraph` geometry.
public enum MeshBuilder {
    public static func build(
        graph: CADGraph,
        camera: Camera2D,
        unitSystem: UnitSystem = .meters,
        preview: DrawingPreviewState = DrawingPreviewState(),
        showDimensions: Bool = true
    ) -> CADRenderBatch {
        var fillVertices: [GPUFillVertex] = []
        var lineVertices: [GPULineVertex] = []
        var labels: [GPULabelItem] = []

        func toFloat2(_ v: Vec2) -> SIMD2<Float> {
            SIMD2<Float>(Float(v.x), Float(v.y))
        }

        func toColor4(_ c: CADColor) -> SIMD4<Float> {
            SIMD4<Float>(Float(c.r), Float(c.g), Float(c.b), Float(c.a))
        }

        func appendLine(
            from a: Vec2,
            to b: Vec2,
            thicknessPoints: Float,
            color: SIMD4<Float>,
            dashPoints: Float = 0,
            gapPoints: Float = 0
        ) {
            guard a.distanceSquared(to: b) > 1e-12 else { return }
            let p0 = toFloat2(a)
            let p1 = toFloat2(b)
            // 2 triangles (6 vertices) expanding segment into a screen-space anti-aliased quad.
            let v00 = GPULineVertex(p0: p0, p1: p1, corner: SIMD2<Float>(-1, 0), thicknessPoints: thicknessPoints, dashPoints: dashPoints, gapPoints: gapPoints, color: color)
            let v10 = GPULineVertex(p0: p0, p1: p1, corner: SIMD2<Float>(1, 0), thicknessPoints: thicknessPoints, dashPoints: dashPoints, gapPoints: gapPoints, color: color)
            let v01 = GPULineVertex(p0: p0, p1: p1, corner: SIMD2<Float>(-1, 1), thicknessPoints: thicknessPoints, dashPoints: dashPoints, gapPoints: gapPoints, color: color)
            let v11 = GPULineVertex(p0: p0, p1: p1, corner: SIMD2<Float>(1, 1), thicknessPoints: thicknessPoints, dashPoints: dashPoints, gapPoints: gapPoints, color: color)
            lineVertices.append(contentsOf: [v00, v10, v11, v00, v11, v01])
        }

        func appendArc(
            center: Vec2,
            radius: Double,
            startAngle: Double,
            sweepAngle: Double,
            segments: Int = 20,
            thicknessPoints: Float,
            color: SIMD4<Float>,
            dashPoints: Float = 0,
            gapPoints: Float = 0
        ) {
            guard radius > 1e-4, segments >= 2 else { return }
            var prev = center + Vec2.unit(angleRadians: startAngle) * radius
            for i in 1...segments {
                let frac = Double(i) / Double(segments)
                let curr = center + Vec2.unit(angleRadians: startAngle + sweepAngle * frac) * radius
                appendLine(from: prev, to: curr, thicknessPoints: thicknessPoints, color: color, dashPoints: dashPoints, gapPoints: gapPoints)
                prev = curr
            }
        }

        // 1. Room floor fills (triangulated via Ear Clipping).
        for room in graph.rooms.values where graph.isLayerVisible(room.layerID) {
            let color = toColor4(room.fillColor)
            for tri in room.triangles {
                guard tri.i0 < room.boundaryPoints.count,
                      tri.i1 < room.boundaryPoints.count,
                      tri.i2 < room.boundaryPoints.count else { continue }
                fillVertices.append(GPUFillVertex(position: toFloat2(room.boundaryPoints[tri.i0]), color: color))
                fillVertices.append(GPUFillVertex(position: toFloat2(room.boundaryPoints[tri.i1]), color: color))
                fillVertices.append(GPUFillVertex(position: toFloat2(room.boundaryPoints[tri.i2]), color: color))
            }

            let titleColor = SIMD4<Float>(0.10, 0.14, 0.22, 1.0)
            let areaColor = SIMD4<Float>(0.32, 0.39, 0.49, 1.0)
            labels.append(GPULabelItem(worldPosition: room.centroid, text: room.name, fontSizePoints: 14, color: titleColor))
            let areaOffset = Vec2(0, -camera.worldDistance(forScreenPoints: 18.0))
            labels.append(GPULabelItem(worldPosition: room.centroid + areaOffset, text: unitSystem.formatArea(room.area), fontSizePoints: 12, color: areaColor))
        }

        // 2. Mitered walls (clean L/T/X junctions + opening cutouts).
        let solvedWalls = WallMiterSolver.solve(graph: graph, visibleLayersOnly: true)
        let selectedColor = SIMD4<Float>(0.15, 0.46, 0.96, 1.0)

        for (wallID, solved) in solvedWalls {
            guard let wall = graph.walls[wallID] else { continue }
            let isSelected = (preview.selectedWallID == wallID)
            let layerColor = graph.layers[wall.layerID]?.color ?? .wallFill
            let fillCol = isSelected ? SIMD4<Float>(0.15, 0.46, 0.96, 0.85) : toColor4(layerColor)
            let strokeCol = isSelected ? selectedColor : SIMD4<Float>(0.08, 0.10, 0.14, 1.0)

            for (t0, t1, t2) in solved.triangles {
                fillVertices.append(GPUFillVertex(position: toFloat2(t0), color: fillCol))
                fillVertices.append(GPUFillVertex(position: toFloat2(t1), color: fillCol))
                fillVertices.append(GPUFillVertex(position: toFloat2(t2), color: fillCol))
            }

            for poly in solved.solidPolygons where poly.count >= 2 {
                for i in 0..<poly.count {
                    appendLine(
                        from: poly[i],
                        to: poly[(i + 1) % poly.count],
                        thicknessPoints: isSelected ? 2.4 : 1.5,
                        color: strokeCol
                    )
                }
            }
        }

        // 3. Parametric openings (doors with swing arcs, double doors, sliding doors, windows).
        for opening in graph.openings.values where graph.isLayerVisible(opening.layerID) {
            guard let wall = graph.walls[opening.wallID],
                  let (wStart, wEnd) = graph.wallEndpoints(opening.wallID) else { continue }
            let wallLen = wStart.distance(to: wEnd)
            guard wallLen > 1e-4 else { continue }

            let dir = (wEnd - wStart).normalized
            let leftNormal = dir.perpendicularCCW
            let swingNormal = opening.swingSide == .left ? leftNormal : -leftNormal

            let sDist = max(0.0, opening.offsetFromStart - opening.width * 0.5)
            let eDist = min(wallLen, opening.offsetFromStart + opening.width * 0.5)
            let actualW = eDist - sDist
            guard actualW > 1e-4 else { continue }

            let pStart = wStart + dir * sDist
            let pEnd = wStart + dir * eDist

            switch opening.kind {
            case .singleDoor:
                let color = toColor4(.doorGreen)
                let hinge = opening.hingeSide == .start ? pStart : pEnd
                let latch = opening.hingeSide == .start ? pEnd : pStart
                let closedDir = (latch - hinge).normalized
                let leafEnd = hinge + swingNormal * actualW
                appendLine(from: hinge, to: leafEnd, thicknessPoints: 2.5, color: color)

                let startAngle = closedDir.angle
                let sweepSign = closedDir.cross(swingNormal) >= 0 ? 1.0 : -1.0
                appendArc(
                    center: hinge,
                    radius: actualW,
                    startAngle: startAngle,
                    sweepAngle: sweepSign * opening.swingAngleRadians,
                    thicknessPoints: 1.4,
                    color: color,
                    dashPoints: 5,
                    gapPoints: 3
                )

            case .doubleDoor:
                let color = toColor4(.doorGreen)
                let halfLeaf = actualW * 0.5
                let mid = pStart.midpoint(to: pEnd)
                // Left leaf
                appendLine(from: pStart, to: pStart + swingNormal * halfLeaf, thicknessPoints: 2.2, color: color)
                let s1 = dir.cross(swingNormal) >= 0 ? 1.0 : -1.0
                appendArc(center: pStart, radius: halfLeaf, startAngle: dir.angle, sweepAngle: s1 * opening.swingAngleRadians, thicknessPoints: 1.3, color: color, dashPoints: 4, gapPoints: 3)
                // Right leaf
                appendLine(from: pEnd, to: pEnd + swingNormal * halfLeaf, thicknessPoints: 2.2, color: color)
                let s2 = (-dir).cross(swingNormal) >= 0 ? 1.0 : -1.0
                appendArc(center: pEnd, radius: halfLeaf, startAngle: (-dir).angle, sweepAngle: s2 * opening.swingAngleRadians, thicknessPoints: 1.3, color: color, dashPoints: 4, gapPoints: 3)
                _ = mid

            case .slidingDoor:
                let color = toColor4(.doorGreen)
                let off = leftNormal * (wall.thickness * 0.22)
                let mid = pStart.midpoint(to: pEnd)
                appendLine(from: pStart + off, to: mid + off, thicknessPoints: 2.4, color: color)
                appendLine(from: mid - off, to: pEnd - off, thicknessPoints: 2.4, color: color)

            case .window, .floorToCeilingWindow:
                let color = toColor4(.windowBlue)
                let halfT = wall.thickness * 0.5
                let outerOff = leftNormal * halfT
                let glassOff = leftNormal * (halfT * 0.35)
                appendLine(from: pStart + outerOff, to: pEnd + outerOff, thicknessPoints: 1.3, color: color)
                appendLine(from: pStart - outerOff, to: pEnd - outerOff, thicknessPoints: 1.3, color: color)
                appendLine(from: pStart + glassOff, to: pEnd + glassOff, thicknessPoints: 2.0, color: color)
                appendLine(from: pStart - glassOff, to: pEnd - glassOff, thicknessPoints: 2.0, color: color)

            case .archway:
                let color = SIMD4<Float>(0.55, 0.58, 0.65, 0.85)
                let off = leftNormal * (wall.thickness * 0.5)
                appendLine(from: pStart + off, to: pEnd + off, thicknessPoints: 1.2, color: color, dashPoints: 4, gapPoints: 4)
                appendLine(from: pStart - off, to: pEnd - off, thicknessPoints: 1.2, color: color, dashPoints: 4, gapPoints: 4)
            }
        }

        // 4. Vector symbols (MEP & furniture).
        for symbol in graph.symbols.values where graph.isLayerVisible(symbol.layerID) {
            let isSelected = (preview.selectedSymbolID == symbol.id)
            let baseColor = graph.layers[symbol.layerID]?.color ?? .furnitureSlate
            let col = isSelected ? selectedColor : toColor4(baseColor)
            let hx = symbol.size.x * 0.5
            let hy = symbol.size.y * 0.5
            let rot = symbol.rotationRadians
            let c = symbol.position

            let corners = [
                c + Vec2(-hx, -hy).rotated(by: rot),
                c + Vec2(hx, -hy).rotated(by: rot),
                c + Vec2(hx, hy).rotated(by: rot),
                c + Vec2(-hx, hy).rotated(by: rot)
            ]

            switch symbol.kind.category {
            case .electrical:
                let r = min(hx, hy)
                appendArc(center: c, radius: r, startAngle: 0, sweepAngle: 2 * .pi, segments: 18, thicknessPoints: 2.0, color: col)
                let pUp = c + Vec2(0, r * 1.4).rotated(by: rot)
                appendLine(from: c, to: pUp, thicknessPoints: 2.0, color: col)

            case .plumbing, .hvac, .furniture:
                for i in 0..<4 {
                    appendLine(from: corners[i], to: corners[(i + 1) % 4], thicknessPoints: isSelected ? 2.4 : 1.6, color: col)
                }
                // Cross-diagonal for fixtures/appliances
                if symbol.kind == .shower || symbol.kind == .radiator {
                    appendLine(from: corners[0], to: corners[2], thicknessPoints: 1.0, color: col)
                    appendLine(from: corners[1], to: corners[3], thicknessPoints: 1.0, color: col)
                }
            }

            if !symbol.label.isEmpty {
                labels.append(GPULabelItem(worldPosition: c, text: symbol.label, fontSizePoints: 10, color: col))
            }
        }

        // 5. Photo pins with directional camera field-of-view cone.
        for pin in graph.photoPins.values where graph.isLayerVisible(pin.layerID) {
            let isSelected = (preview.selectedPhotoPinID == pin.id)
            let col = isSelected ? selectedColor : toColor4(.annotationRed)
            let r = camera.worldDistance(forScreenPoints: 8.0)
            appendArc(center: pin.position, radius: r, startAngle: 0, sweepAngle: 2 * .pi, segments: 16, thicknessPoints: 2.2, color: col)

            let coneLen = r * 2.4
            let leftRay = pin.position + Vec2.unit(angleRadians: pin.headingRadians + 0.45) * coneLen
            let rightRay = pin.position + Vec2.unit(angleRadians: pin.headingRadians - 0.45) * coneLen
            appendLine(from: pin.position, to: leftRay, thicknessPoints: 1.8, color: col)
            appendLine(from: pin.position, to: rightRay, thicknessPoints: 1.8, color: col)
        }

        // 6. Dynamic dimension lines & non-overlapping labels.
        if showDimensions {
            let dimColor = SIMD4<Float>(0.80, 0.16, 0.18, 0.90)
            let annotations = DimensionLayoutSolver.layout(graph: graph, camera: camera, unitSystem: unitSystem)
            for dim in annotations {
                appendLine(from: dim.lineStart, to: dim.lineEnd, thicknessPoints: 1.2, color: dimColor)
                appendLine(from: dim.extensionStartA, to: dim.extensionEndA, thicknessPoints: 1.0, color: dimColor)
                appendLine(from: dim.extensionStartB, to: dim.extensionEndB, thicknessPoints: 1.0, color: dimColor)
                labels.append(GPULabelItem(worldPosition: dim.labelPosition, text: dim.text, fontSizePoints: 11, color: dimColor))
            }
        }

        // 7. Live drawing preview wall + SnapEngine guides & glyphs.
        if let snap = preview.currentSnap {
            let guideColor = SIMD4<Float>(0.02, 0.65, 0.50, 0.85)
            for guide in snap.guideLines {
                appendLine(from: guide.start, to: guide.end, thicknessPoints: 1.4, color: guideColor, dashPoints: 6, gapPoints: 4)
            }

            // Snap glyph at `snap.point`
            if snap.kind != .none {
                let s = camera.worldDistance(forScreenPoints: 7.0)
                let p = snap.point
                switch snap.kind {
                case .endpoint:
                    let box = [Vec2(p.x - s, p.y - s), Vec2(p.x + s, p.y - s), Vec2(p.x + s, p.y + s), Vec2(p.x - s, p.y + s)]
                    for i in 0..<4 { appendLine(from: box[i], to: box[(i + 1) % 4], thicknessPoints: 2.2, color: guideColor) }
                case .intersection:
                    appendLine(from: Vec2(p.x - s, p.y - s), to: Vec2(p.x + s, p.y + s), thicknessPoints: 2.2, color: guideColor)
                    appendLine(from: Vec2(p.x - s, p.y + s), to: Vec2(p.x + s, p.y - s), thicknessPoints: 2.2, color: guideColor)
                case .midpoint:
                    let t0 = Vec2(p.x, p.y + s)
                    let t1 = Vec2(p.x - s, p.y - s)
                    let t2 = Vec2(p.x + s, p.y - s)
                    appendLine(from: t0, to: t1, thicknessPoints: 2.2, color: guideColor)
                    appendLine(from: t1, to: t2, thicknessPoints: 2.2, color: guideColor)
                    appendLine(from: t2, to: t0, thicknessPoints: 2.2, color: guideColor)
                case .perpendicular:
                    appendLine(from: Vec2(p.x - s, p.y), to: Vec2(p.x + s, p.y), thicknessPoints: 2.2, color: guideColor)
                    appendLine(from: Vec2(p.x, p.y), to: Vec2(p.x, p.y + s), thicknessPoints: 2.2, color: guideColor)
                default:
                    appendArc(center: p, radius: s * 0.7, startAngle: 0, sweepAngle: 2 * .pi, segments: 12, thicknessPoints: 1.8, color: guideColor)
                }
            }

            // Live wall preview from `startPoint` to `snap.point`
            if let start = preview.startPoint, start.distance(to: snap.point) > 0.01 {
                let dir = (snap.point - start).normalized
                let off = dir.perpendicularCCW * (preview.previewThickness * 0.5)
                let previewColor = SIMD4<Float>(0.15, 0.46, 0.96, 0.95)
                let previewFill = SIMD4<Float>(0.15, 0.46, 0.96, 0.25)

                let p0 = start - off
                let p1 = snap.point - off
                let p2 = snap.point + off
                let p3 = start + off

                fillVertices.append(contentsOf: [
                    GPUFillVertex(position: toFloat2(p0), color: previewFill),
                    GPUFillVertex(position: toFloat2(p1), color: previewFill),
                    GPUFillVertex(position: toFloat2(p2), color: previewFill),
                    GPUFillVertex(position: toFloat2(p0), color: previewFill),
                    GPUFillVertex(position: toFloat2(p2), color: previewFill),
                    GPUFillVertex(position: toFloat2(p3), color: previewFill)
                ])
                appendLine(from: p0, to: p1, thicknessPoints: 2.0, color: previewColor)
                appendLine(from: p1, to: p2, thicknessPoints: 2.0, color: previewColor)
                appendLine(from: p2, to: p3, thicknessPoints: 2.0, color: previewColor)
                appendLine(from: p3, to: p0, thicknessPoints: 2.0, color: previewColor)

                let len = start.distance(to: snap.point)
                let labelPos = start.midpoint(to: snap.point) + dir.perpendicularCCW * (preview.previewThickness * 0.5 + camera.worldDistance(forScreenPoints: 18.0))
                labels.append(GPULabelItem(worldPosition: labelPos, text: unitSystem.formatLength(len), fontSizePoints: 13, color: previewColor))
            }
        }

        // 8. Selected vertex handle highlight.
        if let vid = preview.selectedVertexID, let v = graph.vertices[vid] {
            let r = camera.worldDistance(forScreenPoints: 7.0)
            appendArc(center: v.position, radius: r, startAngle: 0, sweepAngle: 2 * .pi, segments: 16, thicknessPoints: 2.6, color: selectedColor)
        }

        return CADRenderBatch(fillVertices: fillVertices, lineVertices: lineVertices, labels: labels)
    }
}

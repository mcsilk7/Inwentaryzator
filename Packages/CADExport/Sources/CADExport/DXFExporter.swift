import Foundation
import CADCore

/// Native ASCII AutoCAD DXF (AC1015 / R2000) generator supporting `TABLES` (layers & linetypes),
/// `BLOCKS` (reusable symbol definitions), and `ENTITIES` (`LWPOLYLINE`, `LINE`, `ARC`, `INSERT`, `MTEXT`, `DIMENSION`).
public enum DXFExporter {
    public struct Options: Sendable, Hashable {
        public var unitSystem: UnitSystem
        public var includeDimensions: Bool
        public var includeRoomLabels: Bool
        public var includeSymbols: Bool
        public var textHeightMeters: Double

        public init(
            unitSystem: UnitSystem = .meters,
            includeDimensions: Bool = true,
            includeRoomLabels: Bool = true,
            includeSymbols: Bool = true,
            textHeightMeters: Double = 0.18
        ) {
            self.unitSystem = unitSystem
            self.includeDimensions = includeDimensions
            self.includeRoomLabels = includeRoomLabels
            self.includeSymbols = includeSymbols
            self.textHeightMeters = textHeightMeters
        }
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func export(graph: CADGraph, options: Options = Options()) -> String {
        let scale = options.unitSystem.scaleFromMeters
        var lines: [String] = []
        lines.reserveCapacity(1024)

        func add(_ code: Int, _ value: String) {
            lines.append("\(code)")
            lines.append(value)
        }

        func fmt(_ v: Double) -> String {
            String(format: "%.4f", locale: posixLocale, v)
        }

        func sanitizeLayerName(_ raw: String) -> String {
            let allowed = raw.uppercased().map { ch -> Character in
                (ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-")) ? ch : "_"
            }
            let str = String(allowed)
            return str.isEmpty ? "0" : str
        }

        func layerName(for id: UUID) -> String {
            if let layer = graph.layers[id] {
                return sanitizeLayerName(layer.name)
            }
            return "0"
        }

        func emitLine(layer: String, from a: Vec2, to b: Vec2, linetype: String? = nil) {
            add(0, "LINE")
            add(8, layer)
            if let linetype { add(6, linetype) }
            add(10, fmt(a.x * scale))
            add(20, fmt(a.y * scale))
            add(30, "0.0000")
            add(11, fmt(b.x * scale))
            add(21, fmt(b.y * scale))
            add(31, "0.0000")
        }

        func emitArc(layer: String, center: Vec2, radius: Double, startDeg: Double, endDeg: Double, linetype: String? = nil) {
            add(0, "ARC")
            add(8, layer)
            if let linetype { add(6, linetype) }
            add(10, fmt(center.x * scale))
            add(20, fmt(center.y * scale))
            add(30, "0.0000")
            add(40, fmt(radius * scale))
            add(50, fmt(normalizeDegrees(startDeg)))
            add(51, fmt(normalizeDegrees(endDeg)))
        }

        func emitLWPolyline(layer: String, vertices: [Vec2], closed: Bool = true) {
            guard vertices.count >= 2 else { return }
            add(0, "LWPOLYLINE")
            add(8, layer)
            add(90, "\(vertices.count)")
            add(70, closed ? "1" : "0")
            for v in vertices {
                add(10, fmt(v.x * scale))
                add(20, fmt(v.y * scale))
            }
        }

        func emitMText(layer: String, at pos: Vec2, heightMeters: Double, text: String) {
            add(0, "MTEXT")
            add(8, layer)
            add(10, fmt(pos.x * scale))
            add(20, fmt(pos.y * scale))
            add(30, "0.0000")
            add(40, fmt(heightMeters * scale))
            add(41, fmt(max(heightMeters * 14.0 * scale, 1.0)))
            add(71, "5") // Middle-center attachment
            add(1, text)
        }

        func emitAlignedDimension(layer: String, p1: Vec2, p2: Vec2, dimLinePoint: Vec2, text: String) {
            let mid = (p1 + p2) * 0.5
            let textPos = dimLinePoint
            add(0, "DIMENSION")
            add(8, layer)
            add(10, fmt(dimLinePoint.x * scale))
            add(20, fmt(dimLinePoint.y * scale))
            add(30, "0.0000")
            add(11, fmt(textPos.x * scale))
            add(21, fmt(textPos.y * scale))
            add(31, "0.0000")
            add(70, "1") // Aligned dimension
            add(1, text)
            add(13, fmt(p1.x * scale))
            add(23, fmt(p1.y * scale))
            add(33, "0.0000")
            add(14, fmt(p2.x * scale))
            add(24, fmt(p2.y * scale))
            add(34, "0.0000")
            _ = mid
        }

        // MARK: - HEADER
        let insunitsCode: Int
        switch options.unitSystem {
        case .millimeters: insunitsCode = 4
        case .centimeters: insunitsCode = 5
        case .meters: insunitsCode = 6
        }

        add(0, "SECTION")
        add(2, "HEADER")
        add(9, "$ACADVER")
        add(1, "AC1015")
        add(9, "$INSUNITS")
        add(70, "\(insunitsCode)")
        add(9, "$MEASUREMENT")
        add(70, "1")
        add(0, "ENDSEC")

        // MARK: - TABLES (LTYPE + LAYER)
        add(0, "SECTION")
        add(2, "TABLES")

        add(0, "TABLE")
        add(2, "LTYPE")
        add(70, "2")
        add(0, "LTYPE")
        add(2, "CONTINUOUS")
        add(70, "0")
        add(3, "Solid line")
        add(72, "65")
        add(73, "0")
        add(40, "0.0000")
        add(0, "LTYPE")
        add(2, "DASHED")
        add(70, "0")
        add(3, "Dashed __ __ __")
        add(72, "65")
        add(73, "2")
        add(40, fmt(0.20 * scale))
        add(49, fmt(0.12 * scale))
        add(49, fmt(-0.08 * scale))
        add(0, "ENDTAB")

        let sortedLayers = graph.layers.values.sorted { $0.zOrder < $1.zOrder }
        add(0, "TABLE")
        add(2, "LAYER")
        add(70, "\(sortedLayers.count + 1)")
        for layer in sortedLayers {
            add(0, "LAYER")
            add(2, sanitizeLayerName(layer.name))
            add(70, layer.isLocked ? "4" : "0")
            add(62, "\(aciColor(for: layer.color))")
            add(6, "CONTINUOUS")
        }
        add(0, "LAYER")
        add(2, "DIMENSIONS")
        add(70, "0")
        add(62, "1")
        add(6, "CONTINUOUS")
        add(0, "ENDTAB")
        add(0, "ENDSEC")

        // MARK: - BLOCKS (Reusable symbol definitions centered at origin in unit 1x1 normalized box)
        add(0, "SECTION")
        add(2, "BLOCKS")
        let usedSymbolKinds = Set(graph.symbols.values.map(\.kind)).sorted { $0.rawValue < $1.rawValue }
        for kind in usedSymbolKinds {
            let blockName = "SYM_\(kind.rawValue.uppercased())"
            add(0, "BLOCK")
            add(8, "0")
            add(2, blockName)
            add(70, "0")
            add(10, "0.0000")
            add(20, "0.0000")
            add(30, "0.0000")

            switch kind.category {
            case .electrical:
                // Circle + tick in unit box (-0.5..0.5)
                add(0, "CIRCLE")
                add(8, "0")
                add(10, "0.0000")
                add(20, "0.0000")
                add(30, "0.0000")
                add(40, fmt(0.45 * scale))
                emitLine(layer: "0", from: Vec2(0, 0), to: Vec2(0, 0.70))
            case .plumbing, .hvac, .furniture:
                emitLWPolyline(
                    layer: "0",
                    vertices: [Vec2(-0.5, -0.5), Vec2(0.5, -0.5), Vec2(0.5, 0.5), Vec2(-0.5, 0.5)],
                    closed: true
                )
            }

            add(0, "ENDBLK")
            add(8, "0")
        }
        add(0, "ENDSEC")

        // MARK: - ENTITIES
        add(0, "SECTION")
        add(2, "ENTITIES")

        // 1. Rooms as closed LWPOLYLINE + MTEXT labels.
        for room in graph.rooms.values.sorted(by: { $0.name < $1.name }) where graph.isLayerVisible(room.layerID) {
            let lName = layerName(for: room.layerID)
            emitLWPolyline(layer: lName, vertices: room.boundaryPoints, closed: true)
            if options.includeRoomLabels {
                let areaStr = options.unitSystem.formatArea(room.area)
                emitMText(layer: lName, at: room.centroid, heightMeters: options.textHeightMeters, text: "\(room.name)\\P\(areaStr)")
            }
        }

        // 2. Mitered solid wall polygons as closed LWPOLYLINE entities.
        let solvedWalls = WallMiterSolver.solve(graph: graph, visibleLayersOnly: true)
        for wall in graph.walls.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            guard let solved = solvedWalls[wall.id] else { continue }
            let lName = layerName(for: wall.layerID)
            for poly in solved.solidPolygons {
                emitLWPolyline(layer: lName, vertices: poly, closed: true)
            }

            if options.includeDimensions, let (a, b) = graph.wallEndpoints(wall.id) {
                let len = a.distance(to: b)
                if len > 0.05 {
                    let normal = (b - a).normalized.perpendicularCCW
                    let dimPoint = a.midpoint(to: b) + normal * (wall.thickness * 0.5 + 0.35)
                    emitAlignedDimension(
                        layer: "DIMENSIONS",
                        p1: a,
                        p2: b,
                        dimLinePoint: dimPoint,
                        text: options.unitSystem.formatLength(len)
                    )
                }
            }
        }

        // 3. Openings (doors with LINE + ARC, windows with parallel LINEs).
        for opening in graph.openings.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where graph.isLayerVisible(opening.layerID) {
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
            let lName = layerName(for: opening.layerID)

            switch opening.kind {
            case .singleDoor:
                let hinge = opening.hingeSide == .start ? pStart : pEnd
                let latch = opening.hingeSide == .start ? pEnd : pStart
                let closedDir = (latch - hinge).normalized
                emitLine(layer: lName, from: hinge, to: hinge + swingNormal * actualW)

                let a0 = closedDir.angle * 180.0 / .pi
                let a1 = swingNormal.angle * 180.0 / .pi
                if closedDir.cross(swingNormal) >= 0 {
                    emitArc(layer: lName, center: hinge, radius: actualW, startDeg: a0, endDeg: a1, linetype: "DASHED")
                } else {
                    emitArc(layer: lName, center: hinge, radius: actualW, startDeg: a1, endDeg: a0, linetype: "DASHED")
                }

            case .doubleDoor:
                let halfLeaf = actualW * 0.5
                emitLine(layer: lName, from: pStart, to: pStart + swingNormal * halfLeaf)
                emitLine(layer: lName, from: pEnd, to: pEnd + swingNormal * halfLeaf)
                let aStart = dir.angle * 180.0 / .pi
                let aSwing = swingNormal.angle * 180.0 / .pi
                emitArc(layer: lName, center: pStart, radius: halfLeaf, startDeg: min(aStart, aSwing), endDeg: max(aStart, aSwing), linetype: "DASHED")
                let aEnd = (-dir).angle * 180.0 / .pi
                emitArc(layer: lName, center: pEnd, radius: halfLeaf, startDeg: min(aEnd, aSwing), endDeg: max(aEnd, aSwing), linetype: "DASHED")

            case .slidingDoor:
                let off = leftNormal * (wall.thickness * 0.20)
                let mid = pStart.midpoint(to: pEnd)
                emitLine(layer: lName, from: pStart + off, to: mid + off)
                emitLine(layer: lName, from: mid - off, to: pEnd - off)

            case .window, .floorToCeilingWindow:
                let off = leftNormal * (wall.thickness * 0.25)
                emitLine(layer: lName, from: pStart + off, to: pEnd + off)
                emitLine(layer: lName, from: pStart - off, to: pEnd - off)

            case .archway:
                let off = leftNormal * (wall.thickness * 0.5)
                emitLine(layer: lName, from: pStart + off, to: pEnd + off, linetype: "DASHED")
                emitLine(layer: lName, from: pStart - off, to: pEnd - off, linetype: "DASHED")
            }
        }

        // 4. Symbols as INSERT block references.
        if options.includeSymbols {
            for symbol in graph.symbols.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where graph.isLayerVisible(symbol.layerID) {
                let lName = layerName(for: symbol.layerID)
                let blockName = "SYM_\(symbol.kind.rawValue.uppercased())"
                add(0, "INSERT")
                add(8, lName)
                add(2, blockName)
                add(10, fmt(symbol.position.x * scale))
                add(20, fmt(symbol.position.y * scale))
                add(30, "0.0000")
                add(41, fmt(symbol.size.x))
                add(42, fmt(symbol.size.y))
                add(43, "1.0000")
                add(50, fmt(normalizeDegrees(symbol.rotationRadians * 180.0 / .pi)))
            }
        }

        add(0, "ENDSEC")
        add(0, "EOF")

        return lines.joined(separator: "\n") + "\n"
    }

    public static func exportData(graph: CADGraph, options: Options = Options()) -> Data {
        Data(export(graph: graph, options: options).utf8)
    }

    private static func normalizeDegrees(_ deg: Double) -> Double {
        let mod = deg.truncatingRemainder(dividingBy: 360.0)
        return mod < 0 ? mod + 360.0 : mod
    }

    private static func aciColor(for c: CADColor) -> Int {
        if c.r > 0.7 && c.g < 0.3 && c.b < 0.3 { return 1 } // Red
        if c.r > 0.7 && c.g > 0.4 && c.b < 0.2 { return 2 } // Yellow/Amber
        if c.g > 0.5 && c.r < 0.3 && c.b < 0.4 { return 3 } // Green
        if c.b > 0.6 && c.g > 0.4 && c.r < 0.3 { return 4 } // Cyan
        if c.b > 0.6 && c.r < 0.3 { return 5 }              // Blue
        return 7                                             // White/Black
    }
}

#if canImport(UIKit) && os(iOS)
import Foundation
import UIKit
import CADCore

/// Vector PDF floorplan exporter using `UIGraphicsPDFRenderer` with architectural scales (1:50, 1:100),
/// A4/A3 sheets, room schedules, and an architectural title block.
public enum PDFExporter {
    public enum PaperFormat: String, CaseIterable, Sendable, Hashable {
        case a4Landscape
        case a4Portrait
        case a3Landscape
        case a3Portrait

        /// Page size in PDF points (`1 mm = 72 / 25.4 pt`).
        public var sizePoints: CGSize {
            let mmToPt: CGFloat = 72.0 / 25.4
            switch self {
            case .a4Landscape: return CGSize(width: 297 * mmToPt, height: 210 * mmToPt)
            case .a4Portrait:  return CGSize(width: 210 * mmToPt, height: 297 * mmToPt)
            case .a3Landscape: return CGSize(width: 420 * mmToPt, height: 297 * mmToPt)
            case .a3Portrait:  return CGSize(width: 297 * mmToPt, height: 420 * mmToPt)
            }
        }
    }

    public enum DrawingScale: Sendable, Hashable {
        case fixed(denominator: Int) // e.g. 50 -> 1:50, 100 -> 1:100
        case autoFit

        public var label: String {
            switch self {
            case .fixed(let d): return "1:\(d)"
            case .autoFit: return "Auto"
            }
        }
    }

    public struct Options: Sendable, Hashable {
        public var paper: PaperFormat
        public var scale: DrawingScale
        public var unitSystem: UnitSystem
        public var includeTitleBlock: Bool

        public init(
            paper: PaperFormat = .a4Landscape,
            scale: DrawingScale = .fixed(denominator: 50),
            unitSystem: UnitSystem = .meters,
            includeTitleBlock: Bool = true
        ) {
            self.paper = paper
            self.scale = scale
            self.unitSystem = unitSystem
            self.includeTitleBlock = includeTitleBlock
        }
    }

    /// Renders `document` into crisp vector PDF `Data`.
    public static func export(document: CADDocument, options: Options = Options()) -> Data {
        let pageSize = options.paper.sizePoints
        let pageRect = CGRect(origin: .zero, size: pageSize)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: document.name,
            kCGPDFContextCreator as String: "Inwentaryzator CAD"
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        return renderer.pdfData { ctx in
            ctx.beginPage()
            drawSheet(
                in: ctx.cgContext,
                pageRect: pageRect,
                document: document,
                options: options
            )
        }
    }

    private static func drawSheet(
        in cg: CGContext,
        pageRect: CGRect,
        document: CADDocument,
        options: Options
    ) {
        let margin: CGFloat = 28
        let frameRect = pageRect.insetBy(dx: margin, dy: margin)
        let titleBlockHeight: CGFloat = options.includeTitleBlock ? 84 : 0
        let drawingArea = CGRect(
            x: frameRect.minX + 12,
            y: frameRect.minY + 12,
            width: frameRect.width - 24,
            height: frameRect.height - titleBlockHeight - 24
        )

        // Outer sheet frame.
        cg.setStrokeColor(UIColor(white: 0.15, alpha: 1.0).cgColor)
        cg.setLineWidth(1.2)
        cg.stroke(frameRect)

        let graph = document.graph
        let bounds = graph.boundingBox(padding: 0.6) ?? Rect2D(minX: 0, minY: 0, maxX: 5, maxY: 4)

        // Compute PDF points per world meter.
        let ptPerMeterPhysical: Double = (72.0 / 25.4) * 1000.0 // 1m at 1:1 = 2834.65 pt
        let ptsPerMeter: Double
        let resolvedScaleLabel: String

        switch options.scale {
        case .fixed(let denom):
            let fixedPPM = ptPerMeterPhysical / Double(max(denom, 1))
            let fitPPM = min(Double(drawingArea.width) / max(bounds.width, 0.5),
                             Double(drawingArea.height) / max(bounds.height, 0.5))
            if fixedPPM <= fitPPM {
                ptsPerMeter = fixedPPM
                resolvedScaleLabel = "1:\(denom)"
            } else {
                ptsPerMeter = fitPPM
                let effectiveDenom = Int((ptPerMeterPhysical / max(fitPPM, 1.0)).rounded())
                resolvedScaleLabel = "1:\(effectiveDenom) (fit)"
            }
        case .autoFit:
            let fitPPM = min(Double(drawingArea.width) / max(bounds.width, 0.5),
                             Double(drawingArea.height) / max(bounds.height, 0.5))
            ptsPerMeter = fitPPM
            let effectiveDenom = Int((ptPerMeterPhysical / max(fitPPM, 1.0)).rounded())
            resolvedScaleLabel = "1:\(effectiveDenom)"
        }

        let centerWorld = bounds.center
        func toPDF(_ p: Vec2) -> CGPoint {
            let x = drawingArea.midX + CGFloat((p.x - centerWorld.x) * ptsPerMeter)
            let y = drawingArea.midY - CGFloat((p.y - centerWorld.y) * ptsPerMeter)
            return CGPoint(x: x, y: y)
        }

        // Clip to drawing viewport.
        cg.saveGState()
        cg.clip(to: drawingArea)

        // 1. Rooms fill & labels.
        for room in graph.rooms.values where graph.isLayerVisible(room.layerID) {
            guard room.boundaryPoints.count >= 3 else { continue }
            cg.beginPath()
            cg.move(to: toPDF(room.boundaryPoints[0]))
            for pt in room.boundaryPoints.dropFirst() {
                cg.addLine(to: toPDF(pt))
            }
            cg.closePath()
            cg.setFillColor(
                UIColor(
                    red: room.fillColor.r,
                    green: room.fillColor.g,
                    blue: room.fillColor.b,
                    alpha: room.fillColor.a
                ).cgColor
            )
            cg.fillPath()

            let labelPos = toPDF(room.centroid)
            drawCenteredText("\(room.name)\n\(options.unitSystem.formatArea(room.area))", at: labelPos, fontSize: 9, color: .darkGray)
        }

        // 2. Mitered walls.
        let solvedWalls = WallMiterSolver.solve(graph: graph, visibleLayersOnly: true)
        for wall in graph.walls.values {
            guard let solved = solvedWalls[wall.id] else { continue }
            for poly in solved.solidPolygons where poly.count >= 3 {
                cg.beginPath()
                cg.move(to: toPDF(poly[0]))
                for pt in poly.dropFirst() { cg.addLine(to: toPDF(pt)) }
                cg.closePath()
                cg.setFillColor(UIColor(white: 0.22, alpha: 1.0).cgColor)
                cg.setStrokeColor(UIColor(white: 0.08, alpha: 1.0).cgColor)
                cg.setLineWidth(0.75)
                cg.drawPath(using: .fillStroke)
            }

            // Wall dimension text.
            if let (a, b) = graph.wallEndpoints(wall.id) {
                let len = a.distance(to: b)
                if len > 0.1 {
                    let normal = (b - a).normalized.perpendicularCCW
                    let pos = toPDF(a.midpoint(to: b) + normal * (wall.thickness * 0.5 + 0.24))
                    drawCenteredText(options.unitSystem.formatLength(len), at: pos, fontSize: 7.5, color: .systemRed)
                }
            }
        }

        // 3. Openings (doors & windows).
        for opening in graph.openings.values where graph.isLayerVisible(opening.layerID) {
            guard let wall = graph.walls[opening.wallID],
                  let (a, b) = graph.wallEndpoints(opening.wallID) else { continue }
            let len = a.distance(to: b)
            guard len > 1e-4 else { continue }
            let dir = (b - a).normalized
            let leftN = dir.perpendicularCCW
            let swingN = opening.swingSide == .left ? leftN : -leftN
            let s = max(0, opening.offsetFromStart - opening.width * 0.5)
            let e = min(len, opening.offsetFromStart + opening.width * 0.5)
            let w = e - s
            guard w > 1e-4 else { continue }

            let pStart = a + dir * s
            let pEnd = a + dir * e

            switch opening.kind {
            case .singleDoor, .doubleDoor:
                let hinge = opening.hingeSide == .start ? pStart : pEnd
                let leafEnd = hinge + swingN * w
                cg.setStrokeColor(UIColor.systemGreen.cgColor)
                cg.setLineWidth(1.2)
                cg.move(to: toPDF(hinge))
                cg.addLine(to: toPDF(leafEnd))
                cg.strokePath()

                // Swing arc
                let latch = opening.hingeSide == .start ? pEnd : pStart
                let closedDir = (latch - hinge).normalized
                let rPt = CGFloat(w * ptsPerMeter)
                let startAnglePDF = CGFloat(-closedDir.angle)
                let endAnglePDF = CGFloat(-swingN.angle)
                let clockwise = closedDir.cross(swingNormal: swingN) >= 0
                cg.setLineDash(phase: 0, lengths: [3, 2])
                cg.addArc(center: toPDF(hinge), radius: rPt, startAngle: startAnglePDF, endAngle: endAnglePDF, clockwise: clockwise)
                cg.strokePath()
                cg.setLineDash(phase: 0, lengths: [])

            case .window, .floorToCeilingWindow:
                let off = leftN * (wall.thickness * 0.25)
                cg.setStrokeColor(UIColor.systemBlue.cgColor)
                cg.setLineWidth(1.0)
                cg.move(to: toPDF(pStart + off))
                cg.addLine(to: toPDF(pEnd + off))
                cg.move(to: toPDF(pStart - off))
                cg.addLine(to: toPDF(pEnd - off))
                cg.strokePath()

            case .slidingDoor, .archway:
                cg.setStrokeColor(UIColor.gray.cgColor)
                cg.setLineWidth(0.9)
                cg.setLineDash(phase: 0, lengths: [3, 2])
                cg.move(to: toPDF(pStart))
                cg.addLine(to: toPDF(pEnd))
                cg.strokePath()
                cg.setLineDash(phase: 0, lengths: [])
            }
        }

        // 4. Symbols.
        for symbol in graph.symbols.values where graph.isLayerVisible(symbol.layerID) {
            let hx = symbol.size.x * 0.5
            let hy = symbol.size.y * 0.5
            let rot = symbol.rotationRadians
            let c = symbol.position
            let corners = [
                toPDF(c + Vec2(-hx, -hy).rotated(by: rot)),
                toPDF(c + Vec2(hx, -hy).rotated(by: rot)),
                toPDF(c + Vec2(hx, hy).rotated(by: rot)),
                toPDF(c + Vec2(-hx, hy).rotated(by: rot))
            ]
            cg.setStrokeColor(UIColor.systemIndigo.cgColor)
            cg.setLineWidth(0.8)
            cg.beginPath()
            cg.move(to: corners[0])
            for pt in corners.dropFirst() { cg.addLine(to: pt) }
            cg.closePath()
            cg.strokePath()
        }

        cg.restoreGState()

        // 5. Architectural Title Block (Tabelka rysunkowa).
        if options.includeTitleBlock {
            let tbRect = CGRect(
                x: frameRect.minX,
                y: frameRect.maxY - titleBlockHeight,
                width: frameRect.width,
                height: titleBlockHeight
            )
            cg.setStrokeColor(UIColor(white: 0.15, alpha: 1.0).cgColor)
            cg.setLineWidth(1.0)
            cg.stroke(tbRect)

            let takeoff = TakeoffEngine.calculate(graph: graph, catalog: document.pricingCatalog)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            let dateStr = formatter.string(from: document.modifiedAt)

            let leftText = """
            PROJEKT: \(document.name)
            KLIENT:  \(document.metadata.clientName.isEmpty ? "-" : document.metadata.clientName)
            ADRES:   \(document.metadata.projectAddress.isEmpty ? "-" : document.metadata.projectAddress)
            AUTOR:   \(document.metadata.authorName.isEmpty ? "-" : document.metadata.authorName)
            """
            let rightText = """
            SKALA:        \(resolvedScaleLabel)
            DATA:         \(dateStr)
            POWIERZCHNIA: \(options.unitSystem.formatArea(takeoff.totalFloorAreaSqM))
            DŁ. ŚCIAN:    \(options.unitSystem.formatLength(takeoff.totalWallLengthMeters))
            """

            let col1 = CGRect(x: tbRect.minX + 10, y: tbRect.minY + 8, width: tbRect.width * 0.55, height: tbRect.height - 16)
            let col2 = CGRect(x: tbRect.minX + tbRect.width * 0.58, y: tbRect.minY + 8, width: tbRect.width * 0.40, height: tbRect.height - 16)

            // Vertical divider
            cg.move(to: CGPoint(x: tbRect.minX + tbRect.width * 0.56, y: tbRect.minY))
            cg.addLine(to: CGPoint(x: tbRect.minX + tbRect.width * 0.56, y: tbRect.maxY))
            cg.strokePath()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 8.5, weight: .regular),
                .foregroundColor: UIColor.black
            ]
            (leftText as NSString).draw(in: col1, withAttributes: attrs)
            (rightText as NSString).draw(in: col2, withAttributes: attrs)
        }
    }

    private static func drawCenteredText(_ text: String, at point: CGPoint, fontSize: CGFloat, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .medium),
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let rect = CGRect(
            x: point.x - size.width * 0.5,
            y: point.y - size.height * 0.5,
            width: size.width,
            height: size.height
        )
        ns.draw(in: rect, withAttributes: attrs)
    }
}

private extension Vec2 {
    func cross(swingNormal other: Vec2) -> Double {
        self.cross(other)
    }
}
#endif

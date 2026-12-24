import Foundation

/// Exports 2D `Room` floorplans to clean architectural SVG for previewing in browsers or editors.
public enum SVGExporter {
    public struct Options: Sendable, Hashable {
        /// Scale in SVG pixels per meter.
        public var pixelsPerMeter: Double
        /// Outer margin around the floorplan in SVG pixels.
        public var paddingPixels: Double
        public var includeGrid: Bool
        public var includeWallDimensions: Bool
        public var includeRoomLabel: Bool

        public init(
            pixelsPerMeter: Double = 100.0,
            paddingPixels: Double = 60.0,
            includeGrid: Bool = true,
            includeWallDimensions: Bool = true,
            includeRoomLabel: Bool = true
        ) {
            self.pixelsPerMeter = pixelsPerMeter
            self.paddingPixels = paddingPixels
            self.includeGrid = includeGrid
            self.includeWallDimensions = includeWallDimensions
            self.includeRoomLabel = includeRoomLabel
        }
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    /// Exports a `Room` to a standalone SVG string.
    public static func export(room: Room, options: Options = Options()) -> String {
        guard !room.walls.isEmpty else {
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100" width="200" height="100">
              <rect width="100%" height="100%" fill="#ffffff"/>
              <text x="100" y="55" text-anchor="middle" font-family="sans-serif" font-size="14" fill="#64748b">Empty Room</text>
            </svg>
            """
        }

        let allPoints = room.walls.flatMap { [$0.start, $0.end] }
        let minX = allPoints.map(\.x).min() ?? 0
        let maxX = allPoints.map(\.x).max() ?? 1
        let minY = allPoints.map(\.y).min() ?? 0
        let maxY = allPoints.map(\.y).max() ?? 1

        let ppm = options.pixelsPerMeter
        let pad = options.paddingPixels
        let widthPx = max((maxX - minX) * ppm + pad * 2, 120)
        let heightPx = max((maxY - minY) * ppm + pad * 2, 120)

        func fmt(_ value: Double) -> String {
            String(format: "%.2f", locale: posixLocale, value)
        }

        // Convert CAD coordinates (+Y up) to SVG coordinates (+Y down).
        func toSVG(_ p: Point2D) -> (x: Double, y: Double) {
            let sx = (p.x - minX) * ppm + pad
            let sy = (maxY - p.y) * ppm + pad
            return (sx, sy)
        }

        var elements: [String] = []
        elements.append(
            """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(fmt(widthPx)) \(fmt(heightPx))" width="\(fmt(widthPx))" height="\(fmt(heightPx))">
              <rect width="100%" height="100%" fill="#ffffff"/>
            """
        )

        // Optional 1-meter architectural grid.
        if options.includeGrid {
            elements.append("  <g id=\"grid\" stroke=\"#e2e8f0\" stroke-width=\"1\">")
            let startGridX = Int(floor(minX))
            let endGridX = Int(ceil(maxX))
            for gx in startGridX...endGridX {
                let top = toSVG(Point2D(x: Double(gx), y: maxY))
                let bottom = toSVG(Point2D(x: Double(gx), y: minY))
                elements.append(
                    "    <line x1=\"\(fmt(top.x))\" y1=\"\(fmt(top.y))\" x2=\"\(fmt(bottom.x))\" y2=\"\(fmt(bottom.y))\"/>"
                )
            }
            let startGridY = Int(floor(minY))
            let endGridY = Int(ceil(maxY))
            for gy in startGridY...endGridY {
                let left = toSVG(Point2D(x: minX, y: Double(gy)))
                let right = toSVG(Point2D(x: maxX, y: Double(gy)))
                elements.append(
                    "    <line x1=\"\(fmt(left.x))\" y1=\"\(fmt(left.y))\" x2=\"\(fmt(right.x))\" y2=\"\(fmt(right.y))\"/>"
                )
            }
            elements.append("  </g>")
        }

        // Floor fill polygon if walls form a closed boundary.
        let floorVertices = room.floorVertices()
        if floorVertices.count >= 3 {
            let pointList = floorVertices.map { v -> String in
                let p = toSVG(v)
                return "\(fmt(p.x)),\(fmt(p.y))"
            }.joined(separator: " ")
            elements.append("  <polygon id=\"floor\" points=\"\(pointList)\" fill=\"#f8fafc\" stroke=\"none\"/>")
        }

        // Walls (split around openings).
        elements.append("  <g id=\"walls\" stroke=\"#1e293b\" stroke-linecap=\"square\">")
        for wall in room.walls {
            let wallLen = wall.length
            guard wallLen > 1e-6 else { continue }
            let dir = (wall.end - wall.start).normalized
            let strokeWidth = max(wall.thickness * ppm, 3.0)

            let solids = DXFExporter.solidWallIntervals(wallLength: wallLen, openings: wall.openings)
            for (segStart, segEnd) in solids {
                let p1 = toSVG(wall.start + dir * segStart)
                let p2 = toSVG(wall.start + dir * segEnd)
                elements.append(
                    "    <line x1=\"\(fmt(p1.x))\" y1=\"\(fmt(p1.y))\" x2=\"\(fmt(p2.x))\" y2=\"\(fmt(p2.y))\" stroke-width=\"\(fmt(strokeWidth))\"/>"
                )
            }
        }
        elements.append("  </g>")

        // Openings (doors with 90-degree swing arcs, double-line windows).
        elements.append("  <g id=\"openings\" fill=\"none\">")
        for wall in room.walls {
            let wallLen = wall.length
            guard wallLen > 1e-6 else { continue }
            let dir = (wall.end - wall.start).normalized
            let normal = dir.perpendicular

            for opening in wall.openings {
                let halfW = opening.width * 0.5
                let startDist = max(0.0, opening.offsetFromStart - halfW)
                let endDist = min(wallLen, opening.offsetFromStart + halfW)
                let actualWidth = endDist - startDist
                guard actualWidth > 1e-4 else { continue }

                let pStartWorld = wall.start + dir * startDist
                let pEndWorld = wall.start + dir * endDist

                switch opening.kind {
                case .door:
                    let leafEndWorld = pStartWorld + normal * actualWidth
                    let pStart = toSVG(pStartWorld)
                    let pEnd = toSVG(pEndWorld)
                    let pLeaf = toSVG(leafEndWorld)
                    let rPx = actualWidth * ppm

                    elements.append(
                        "    <line x1=\"\(fmt(pStart.x))\" y1=\"\(fmt(pStart.y))\" x2=\"\(fmt(pLeaf.x))\" y2=\"\(fmt(pLeaf.y))\" stroke=\"#16a34a\" stroke-width=\"2.5\"/>"
                    )
                    // 90-degree swing arc from closed end to open leaf end (CCW in CAD -> sweep-flag 0 in SVG).
                    elements.append(
                        "    <path d=\"M \(fmt(pEnd.x)) \(fmt(pEnd.y)) A \(fmt(rPx)) \(fmt(rPx)) 0 0 0 \(fmt(pLeaf.x)) \(fmt(pLeaf.y))\" stroke=\"#16a34a\" stroke-width=\"1.5\" stroke-dasharray=\"4 3\"/>"
                    )

                case .window:
                    let offsetVec = normal * 0.03
                    let a1 = toSVG(pStartWorld + offsetVec)
                    let a2 = toSVG(pEndWorld + offsetVec)
                    let b1 = toSVG(pStartWorld - offsetVec)
                    let b2 = toSVG(pEndWorld - offsetVec)

                    elements.append(
                        "    <line x1=\"\(fmt(a1.x))\" y1=\"\(fmt(a1.y))\" x2=\"\(fmt(a2.x))\" y2=\"\(fmt(a2.y))\" stroke=\"#2563eb\" stroke-width=\"2\"/>"
                    )
                    elements.append(
                        "    <line x1=\"\(fmt(b1.x))\" y1=\"\(fmt(b1.y))\" x2=\"\(fmt(b2.x))\" y2=\"\(fmt(b2.y))\" stroke=\"#2563eb\" stroke-width=\"2\"/>"
                    )

                case .doorway:
                    break
                }
            }
        }
        elements.append("  </g>")

        // Wall length dimension labels.
        if options.includeWallDimensions {
            elements.append("  <g id=\"dimensions\" font-family=\"sans-serif\" font-size=\"12\" fill=\"#dc2626\" text-anchor=\"middle\">")
            for wall in room.walls where wall.length > 1e-6 {
                let dir = (wall.end - wall.start).normalized
                let normal = dir.perpendicular
                let labelWorld = wall.midpoint + normal * 0.22
                let labelPos = toSVG(labelWorld)
                let text = String(format: "%.2f m", locale: posixLocale, wall.length)
                elements.append(
                    "    <text x=\"\(fmt(labelPos.x))\" y=\"\(fmt(labelPos.y))\">\(text)</text>"
                )
            }
            elements.append("  </g>")
        }

        // Room name and area label.
        if options.includeRoomLabel {
            let centroidWorld: Point2D
            if !floorVertices.isEmpty {
                centroidWorld = floorVertices.reduce(.zero, +) / Double(floorVertices.count)
            } else {
                centroidWorld = room.walls.map(\.midpoint).reduce(.zero, +) / Double(room.walls.count)
            }
            let center = toSVG(centroidWorld)
            let escapedName = xmlEscape(room.name)
            elements.append("  <g id=\"labels\" font-family=\"sans-serif\" text-anchor=\"middle\">")
            elements.append(
                "    <text x=\"\(fmt(center.x))\" y=\"\(fmt(center.y))\" font-size=\"16\" font-weight=\"bold\" fill=\"#0f172a\">\(escapedName)</text>"
            )

            let roomArea = room.area()
            if roomArea > 0 {
                let areaText = String(format: "%.2f m²", locale: posixLocale, roomArea)
                elements.append(
                    "    <text x=\"\(fmt(center.x))\" y=\"\(fmt(center.y + 20))\" font-size=\"13\" fill=\"#475569\">\(areaText)</text>"
                )
            }
            elements.append("  </g>")
        }

        elements.append("</svg>")
        return elements.joined(separator: "\n") + "\n"
    }

    /// Exports a `Room` as UTF-8 `Data` ready to be saved to a `.svg` file.
    public static func exportData(room: Room, options: Options = Options()) -> Data {
        Data(export(room: room, options: options).utf8)
    }

    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

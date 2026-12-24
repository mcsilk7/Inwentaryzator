import Foundation

/// Exports 2D `Room` floorplans to ASCII AutoCAD DXF (AC1009 / R12) format.
public enum DXFExporter {
    /// Linear drawing unit for exported DXF coordinates.
    public enum Unit: String, Codable, Sendable, Hashable {
        case meters
        case centimeters
        case millimeters

        /// Multiplier converting internal meters to this DXF unit.
        public var scaleFromMeters: Double {
            switch self {
            case .meters: return 1.0
            case .centimeters: return 100.0
            case .millimeters: return 1000.0
            }
        }

        /// DXF `$INSUNITS` code (4 = mm, 5 = cm, 6 = m).
        public var insunitsCode: Int {
            switch self {
            case .millimeters: return 4
            case .centimeters: return 5
            case .meters: return 6
            }
        }

        /// Short unit suffix for dimension labels.
        public var suffix: String {
            switch self {
            case .meters: return "m"
            case .centimeters: return "cm"
            case .millimeters: return "mm"
            }
        }
    }

    public struct Options: Sendable, Hashable {
        public var unit: Unit
        public var includeWallDimensions: Bool
        public var includeRoomLabel: Bool
        /// Text height in meters (scaled automatically to `unit`).
        public var textHeightMeters: Double

        public init(
            unit: Unit = .meters,
            includeWallDimensions: Bool = true,
            includeRoomLabel: Bool = true,
            textHeightMeters: Double = 0.18
        ) {
            self.unit = unit
            self.includeWallDimensions = includeWallDimensions
            self.includeRoomLabel = includeRoomLabel
            self.textHeightMeters = textHeightMeters
        }
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    /// Exports a `Room` to an ASCII DXF string.
    public static func export(room: Room, options: Options = Options()) -> String {
        let scale = options.unit.scaleFromMeters
        var lines: [String] = []
        lines.reserveCapacity(256)

        func add(_ code: Int, _ value: String) {
            lines.append("\(code)")
            lines.append(value)
        }

        func fmt(_ value: Double) -> String {
            String(format: "%.4f", locale: posixLocale, value)
        }

        func addLine(layer: String, from p1: Point2D, to p2: Point2D) {
            add(0, "LINE")
            add(8, layer)
            add(10, fmt(p1.x * scale))
            add(20, fmt(p1.y * scale))
            add(30, "0.0000")
            add(11, fmt(p2.x * scale))
            add(21, fmt(p2.y * scale))
            add(31, "0.0000")
        }

        func addArc(layer: String, center: Point2D, radius: Double, startDegrees: Double, endDegrees: Double) {
            add(0, "ARC")
            add(8, layer)
            add(10, fmt(center.x * scale))
            add(20, fmt(center.y * scale))
            add(30, "0.0000")
            add(40, fmt(radius * scale))
            add(50, fmt(startDegrees))
            add(51, fmt(endDegrees))
        }

        func addText(layer: String, at position: Point2D, height: Double, text: String, rotationDegrees: Double = 0) {
            add(0, "TEXT")
            add(8, layer)
            add(10, fmt(position.x * scale))
            add(20, fmt(position.y * scale))
            add(30, "0.0000")
            add(40, fmt(height * scale))
            add(1, text)
            if rotationDegrees != 0 {
                add(50, fmt(rotationDegrees))
            }
        }

        // HEADER
        add(0, "SECTION")
        add(2, "HEADER")
        add(9, "$ACADVER")
        add(1, "AC1009")
        add(9, "$INSUNITS")
        add(70, "\(options.unit.insunitsCode)")
        add(0, "ENDSEC")

        // TABLES (Layers)
        add(0, "SECTION")
        add(2, "TABLES")
        add(0, "TABLE")
        add(2, "LAYER")
        let layerDefs: [(String, Int)] = [
            ("WALLS", 7),
            ("DOORS", 3),
            ("WINDOWS", 5),
            ("DIMENSIONS", 1),
            ("LABELS", 2)
        ]
        add(70, "\(layerDefs.count)")
        for (name, color) in layerDefs {
            add(0, "LAYER")
            add(2, name)
            add(70, "0")
            add(62, "\(color)")
            add(6, "CONTINUOUS")
        }
        add(0, "ENDTAB")
        add(0, "ENDSEC")

        // ENTITIES
        add(0, "SECTION")
        add(2, "ENTITIES")

        for wall in room.walls {
            let wallLen = wall.length
            guard wallLen > 1e-6 else { continue }

            let dir = (wall.end - wall.start).normalized
            let normal = dir.perpendicular

            // Split wall into solid intervals around openings.
            let solidIntervals = solidWallIntervals(wallLength: wallLen, openings: wall.openings)
            for (segStart, segEnd) in solidIntervals {
                let p1 = wall.start + dir * segStart
                let p2 = wall.start + dir * segEnd
                addLine(layer: "WALLS", from: p1, to: p2)
            }

            // Draw architectural symbols for doors and windows.
            for opening in wall.openings {
                let halfW = opening.width * 0.5
                let startDist = max(0.0, opening.offsetFromStart - halfW)
                let endDist = min(wallLen, opening.offsetFromStart + halfW)
                let actualWidth = endDist - startDist
                guard actualWidth > 1e-4 else { continue }

                let pStart = wall.start + dir * startDist
                let pEnd = wall.start + dir * endDist

                switch opening.kind {
                case .door:
                    // Door leaf perpendicular to wall + 90-degree swing arc.
                    let leafEnd = pStart + normal * actualWidth
                    addLine(layer: "DOORS", from: pStart, to: leafEnd)

                    let wallDeg = normalizeDegrees(wall.angle * 180.0 / .pi)
                    let endDeg = normalizeDegrees(wallDeg + 90.0)
                    addArc(
                        layer: "DOORS",
                        center: pStart,
                        radius: actualWidth,
                        startDegrees: wallDeg,
                        endDegrees: endDeg
                    )

                case .window:
                    // Double parallel glass lines offset by +/- 3 cm along wall normal.
                    let offsetVec = normal * 0.03
                    addLine(layer: "WINDOWS", from: pStart + offsetVec, to: pEnd + offsetVec)
                    addLine(layer: "WINDOWS", from: pStart - offsetVec, to: pEnd - offsetVec)

                case .doorway:
                    // Open passage: wall gap only.
                    break
                }
            }

            // Wall length dimension label.
            if options.includeWallDimensions {
                let labelPos = wall.midpoint + normal * (options.textHeightMeters * 1.2)
                let formattedLength: String
                switch options.unit {
                case .meters:
                    formattedLength = String(format: "%.2f m", locale: posixLocale, wallLen)
                case .centimeters:
                    formattedLength = String(format: "%.0f cm", locale: posixLocale, wallLen * 100.0)
                case .millimeters:
                    formattedLength = String(format: "%.0f mm", locale: posixLocale, wallLen * 1000.0)
                }
                addText(
                    layer: "DIMENSIONS",
                    at: labelPos,
                    height: options.textHeightMeters,
                    text: formattedLength
                )
            }
        }

        // Room name and area label at centroid.
        if options.includeRoomLabel, !room.walls.isEmpty {
            let vertices = room.floorVertices()
            let centroid: Point2D
            if !vertices.isEmpty {
                centroid = vertices.reduce(.zero, +) / Double(vertices.count)
            } else {
                centroid = room.walls.map(\.midpoint).reduce(.zero, +) / Double(room.walls.count)
            }

            addText(
                layer: "LABELS",
                at: centroid,
                height: options.textHeightMeters * 1.25,
                text: room.name
            )

            let roomArea = room.area()
            if roomArea > 0 {
                let areaLabel = String(format: "%.2f m2", locale: posixLocale, roomArea)
                let areaPos = Point2D(x: centroid.x, y: centroid.y - options.textHeightMeters * 1.8)
                addText(
                    layer: "LABELS",
                    at: areaPos,
                    height: options.textHeightMeters,
                    text: areaLabel
                )
            }
        }

        add(0, "ENDSEC")
        add(0, "EOF")

        return lines.joined(separator: "\n") + "\n"
    }

    /// Exports a `Room` as UTF-8 `Data` ready to be written to a `.dxf` file.
    public static func exportData(room: Room, options: Options = Options()) -> Data {
        Data(export(room: room, options: options).utf8)
    }

    /// Computes solid `[start, end]` intervals along `[0, wallLength]` excluding openings.
    internal static func solidWallIntervals(
        wallLength: Double,
        openings: [Opening]
    ) -> [(Double, Double)] {
        guard wallLength > 0 else { return [] }
        guard !openings.isEmpty else { return [(0.0, wallLength)] }

        let cutIntervals: [(Double, Double)] = openings
            .compactMap { opening in
                let a = max(0.0, opening.offsetFromStart - opening.width * 0.5)
                let b = min(wallLength, opening.offsetFromStart + opening.width * 0.5)
                return b > a ? (a, b) : nil
            }
            .sorted { $0.0 < $1.0 }

        var mergedCuts: [(Double, Double)] = []
        for interval in cutIntervals {
            if let last = mergedCuts.last, interval.0 <= last.1 {
                mergedCuts[mergedCuts.count - 1] = (last.0, max(last.1, interval.1))
            } else {
                mergedCuts.append(interval)
            }
        }

        var solids: [(Double, Double)] = []
        var cursor = 0.0
        for cut in mergedCuts {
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

    private static func normalizeDegrees(_ deg: Double) -> Double {
        let mod = deg.truncatingRemainder(dividingBy: 360.0)
        return mod < 0 ? mod + 360.0 : mod
    }
}

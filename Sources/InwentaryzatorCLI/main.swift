import Foundation
import InwentaryzacjaCore

/// Builds a realistic mock 3D RoomPlan scan of an L-shaped room (6m x 4.5m minus 2.5m x 2m cutout = 22.0 m^2)
/// with slight LiDAR corner noise (~5 cm), one entry door, and two windows.
func makeSampleLShapedScan() -> RawRoomScan {
    let h = 2.65
    let cy = h * 0.5

    // 2D target outline (in meters):
    // (0,0) -> (6,0) -> (6,2.5) -> (3.5,2.5) -> (3.5,4.5) -> (0,4.5) -> (0,0)
    // Remember: 2D (x, y) corresponds to 3D (x, _, -y)
    let walls: [RawSurface3D] = [
        // South wall: (0,0) -> (6,0), slight 4 cm gap
        RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 3.0, y: cy, z: 0.0, yawRadians: 0),
            dimensions: Point3D(x: 5.96, y: h, z: 0.18)
        ),
        // East lower wall: (6,0) -> (6,2.5)
        RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 6.0, y: cy, z: -1.25, yawRadians: .pi / 2.0),
            dimensions: Point3D(x: 2.46, y: h, z: 0.18)
        ),
        // Inner horizontal wall: (6,2.5) -> (3.5,2.5)
        RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 4.75, y: cy, z: -2.5, yawRadians: .pi),
            dimensions: Point3D(x: 2.46, y: h, z: 0.15)
        ),
        // Inner vertical wall: (3.5,2.5) -> (3.5,4.5)
        RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 3.5, y: cy, z: -3.5, yawRadians: .pi / 2.0),
            dimensions: Point3D(x: 1.96, y: h, z: 0.15)
        ),
        // North wall: (3.5,4.5) -> (0,4.5)
        RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 1.75, y: cy, z: -4.5, yawRadians: .pi),
            dimensions: Point3D(x: 3.46, y: h, z: 0.18)
        ),
        // West wall: (0,4.5) -> (0,0)
        RawSurface3D(
            category: .wall,
            transform: .translationAndYaw(x: 0.0, y: cy, z: -2.25, yawRadians: -.pi / 2.0),
            dimensions: Point3D(x: 4.46, y: h, z: 0.18)
        )
    ]

    let openings: [RawSurface3D] = [
        // Entry door on south wall at x = 1.4m
        RawSurface3D(
            category: .door,
            transform: .translationAndYaw(x: 1.4, y: 1.025, z: 0.01, yawRadians: 0),
            dimensions: Point3D(x: 0.9, y: 2.05, z: 0.05)
        ),
        // Large window on south wall at x = 4.2m (sill 0.85m, height 1.4m -> cy = 1.55m)
        RawSurface3D(
            category: .window,
            transform: .translationAndYaw(x: 4.2, y: 1.55, z: -0.01, yawRadians: 0),
            dimensions: Point3D(x: 1.8, y: 1.4, z: 0.05)
        ),
        // Window on north wall at x = 1.75m
        RawSurface3D(
            category: .window,
            transform: .translationAndYaw(x: 1.75, y: 1.55, z: -4.49, yawRadians: .pi),
            dimensions: Point3D(x: 1.5, y: 1.4, z: 0.05)
        )
    ]

    return RawRoomScan(name: "Salon (L-Shape)", surfaces: walls + openings)
}

func runCLI() throws {
    let args = CommandLine.arguments
    var outputDir = "output"
    var dxfUnit: DXFExporter.Unit = .meters

    var i = 1
    while i < args.count {
        switch args[i] {
        case "--output", "-o":
            if i + 1 < args.count {
                outputDir = args[i + 1]
                i += 1
            }
        case "--unit", "-u":
            if i + 1 < args.count {
                switch args[i + 1].lowercased() {
                case "m", "meters": dxfUnit = .meters
                case "cm", "centimeters": dxfUnit = .centimeters
                case "mm", "millimeters": dxfUnit = .millimeters
                default: break
                }
                i += 1
            }
        default:
            break
        }
        i += 1
    }

    let scan = makeSampleLShapedScan()
    let room = RoomProjector.project(scan: scan)

    let fm = FileManager.default
    let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
    try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)

    let svgURL = dirURL.appendingPathComponent("sample_room.svg")
    let dxfURL = dirURL.appendingPathComponent("sample_room.dxf")
    let jsonURL = dirURL.appendingPathComponent("sample_scan.json")

    try SVGExporter.exportData(room: room).write(to: svgURL)
    try DXFExporter.exportData(room: room, options: DXFExporter.Options(unit: dxfUnit)).write(to: dxfURL)

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(scan).write(to: jsonURL)

    let posix = Locale(identifier: "en_US_POSIX")
    print("=== Inwentaryzator CLI ===")
    print("Room:      \(room.name)")
    print("Walls:     \(room.walls.count)")
    print("Openings:  \(room.walls.reduce(0) { $0 + $1.openings.count })")
    print(String(format: "Perimeter: %.2f m", locale: posix, room.perimeter))
    print(String(format: "Area:      %.2f m²", locale: posix, room.area()))
    print("DXF Unit:  \(dxfUnit.rawValue)")
    print("Saved files:")
    print("  - \(svgURL.path)")
    print("  - \(dxfURL.path)")
    print("  - \(jsonURL.path)")
}

do {
    try runCLI()
} catch {
    FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
    exit(1)
}

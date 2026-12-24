#if canImport(SwiftUI) && os(iOS)
import SwiftUI
import UIKit
import InwentaryzacjaCore

/// Interactive 2D floorplan preview with pinch-to-zoom, pan, dimensions, and DXF/SVG export.
public struct FloorPlanCanvasView: View {
    public let room: Room

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var dxfUnit: DXFExporter.Unit = .meters

    public init(room: Room) {
        self.room = room
    }

    public var body: some View {
        VStack(spacing: 0) {
            GeometryReader { _ in
                Canvas { context, size in
                    drawRoom(in: &context, size: size)
                }
                .background(Color(uiColor: .systemBackground))
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            scale = max(0.4, min(lastScale * value.magnification, 5.0))
                        }
                        .onEnded { _ in
                            lastScale = scale
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            offset = CGSize(
                                width: lastOffset.width + value.translation.width,
                                height: lastOffset.height + value.translation.height
                            )
                        }
                        .onEnded { _ in
                            lastOffset = offset
                        }
                )
            }

            summaryBar
        }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("Jednostki DXF", selection: $dxfUnit) {
                        Text("Metry (m)").tag(DXFExporter.Unit.meters)
                        Text("Centymetry (cm)").tag(DXFExporter.Unit.centimeters)
                        Text("Milimetry (mm)").tag(DXFExporter.Unit.millimeters)
                    }
                } label: {
                    Image(systemName: "ruler")
                }

                if let dxfURL = exportTempFile(ext: "dxf", data: DXFExporter.exportData(room: room, options: .init(unit: dxfUnit))) {
                    ShareLink(item: dxfURL) {
                        Label("DXF", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    private var summaryBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: "Powierzchnia: %.2f m²", room.area()))
                    .font(.headline)
                Text(String(format: "Obwód: %.2f m • Ściany: %d • Otwory: %d",
                            room.perimeter,
                            room.walls.count,
                            room.walls.reduce(0) { $0 + $1.openings.count }))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let svgURL = exportTempFile(ext: "svg", data: SVGExporter.exportData(room: room)) {
                ShareLink(item: svgURL) {
                    Text("SVG")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.ultraThinMaterial)
    }

    private func exportTempFile(ext: String, data: Data) -> URL? {
        let safeName = room.name
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName).\(ext)")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    private func drawRoom(in context: inout GraphicsContext, size: CGSize) {
        let points = room.walls.flatMap { [$0.start, $0.end] }
        guard !points.isEmpty else { return }

        let minX = points.map(\.x).min() ?? 0
        let maxX = points.map(\.x).max() ?? 1
        let minY = points.map(\.y).min() ?? 0
        let maxY = points.map(\.y).max() ?? 1

        let roomWidth = max(maxX - minX, 0.5)
        let roomHeight = max(maxY - minY, 0.5)
        let padding: CGFloat = 48
        let baseScale = min(
            (size.width - padding * 2) / CGFloat(roomWidth),
            (size.height - padding * 2) / CGFloat(roomHeight)
        )
        let ppm = baseScale * scale
        let centerX = (minX + maxX) * 0.5
        let centerY = (minY + maxY) * 0.5

        func toScreen(_ p: Point2D) -> CGPoint {
            CGPoint(
                x: size.width * 0.5 + CGFloat(p.x - centerX) * ppm + offset.width,
                y: size.height * 0.5 - CGFloat(p.y - centerY) * ppm + offset.height
            )
        }

        // Floor fill
        let floorVertices = room.floorVertices()
        if floorVertices.count >= 3 {
            var floorPath = Path()
            floorPath.move(to: toScreen(floorVertices[0]))
            for v in floorVertices.dropFirst() {
                floorPath.addLine(to: toScreen(v))
            }
            floorPath.closeSubpath()
            context.fill(floorPath, with: .color(Color.accentColor.opacity(0.08)))
        }

        // Walls & openings
        for wall in room.walls where wall.length > 1e-6 {
            let dir = (wall.end - wall.start).normalized
            let normal = dir.perpendicular

            var wallPath = Path()
            wallPath.move(to: toScreen(wall.start))
            wallPath.addLine(to: toScreen(wall.end))
            context.stroke(
                wallPath,
                with: .color(.primary),
                style: StrokeStyle(lineWidth: max(CGFloat(wall.thickness) * ppm, 3), lineCap: .square)
            )

            for opening in wall.openings {
                let halfW = opening.width * 0.5
                let s = max(0.0, opening.offsetFromStart - halfW)
                let e = min(wall.length, opening.offsetFromStart + halfW)
                let p1 = toScreen(wall.start + dir * s)
                let p2 = toScreen(wall.start + dir * e)

                var openPath = Path()
                openPath.move(to: p1)
                openPath.addLine(to: p2)
                let color: Color = opening.kind == .door ? .green : (opening.kind == .window ? .blue : .orange)
                context.stroke(openPath, with: .color(color), lineWidth: max(CGFloat(wall.thickness) * ppm + 2, 5))
            }

            // Dimension label
            let labelPoint = toScreen(wall.midpoint + normal * 0.22)
            let label = Text(String(format: "%.2f m", wall.length))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.red)
            context.draw(label, at: labelPoint)
        }
    }
}
#endif

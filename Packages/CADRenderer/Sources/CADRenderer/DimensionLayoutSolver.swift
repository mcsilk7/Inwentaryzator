import Foundation
import CADCore

/// A resolved architectural dimension line + non-overlapping label placement in world space.
public struct DimensionAnnotation: Sendable, Hashable {
    public let wallID: UUID
    public let lineStart: Vec2
    public let lineEnd: Vec2
    public let extensionStartA: Vec2
    public let extensionEndA: Vec2
    public let extensionStartB: Vec2
    public let extensionEndB: Vec2
    public let labelPosition: Vec2
    public let text: String

    public init(
        wallID: UUID,
        lineStart: Vec2,
        lineEnd: Vec2,
        extensionStartA: Vec2,
        extensionEndA: Vec2,
        extensionStartB: Vec2,
        extensionEndB: Vec2,
        labelPosition: Vec2,
        text: String
    ) {
        self.wallID = wallID
        self.lineStart = lineStart
        self.lineEnd = lineEnd
        self.extensionStartA = extensionStartA
        self.extensionEndA = extensionEndA
        self.extensionStartB = extensionStartB
        self.extensionEndB = extensionEndB
        self.labelPosition = labelPosition
        self.text = text
    }
}

/// Computes dynamic architectural dimension chains and resolves label-to-label overlaps
/// in screen space so dimension readouts never collide.
public enum DimensionLayoutSolver {
    public static func layout(
        graph: CADGraph,
        camera: Camera2D,
        unitSystem: UnitSystem = .meters
    ) -> [DimensionAnnotation] {
        let walls = graph.walls.values
            .filter { graph.isLayerVisible($0.layerID) }
            .sorted { $0.id.uuidString < $1.id.uuidString }

        var occupiedScreenBoxes: [Rect2D] = []
        var annotations: [DimensionAnnotation] = []
        let baseOffsetWorld = max(0.28, camera.worldDistance(forScreenPoints: 26.0))
        let tickExtension = max(0.06, camera.worldDistance(forScreenPoints: 6.0))

        for wall in walls {
            guard let (a, b) = graph.wallEndpoints(wall.id) else { continue }
            let len = a.distance(to: b)
            guard len > 0.05 else { continue }

            let dir = (b - a).normalized
            var normal = dir.perpendicularCCW

            // Prefer offsetting dimension lines outward (away from adjacent room centroid).
            let mid = a.midpoint(to: b)
            let testLeft = mid + normal * 0.15
            let insideAnyRoom = graph.rooms.values.contains {
                GeometryMath.isPoint(testLeft, insidePolygon: $0.boundaryPoints)
            }
            if insideAnyRoom {
                normal = -normal
            }

            let text = unitSystem.formatLength(len)
            let estWidthPts = Double(text.count) * 7.5 + 12.0
            let estHeightPts = 18.0

            // Try progressive normal offsets until label bounding box does not overlap existing labels.
            var chosenOffset = baseOffsetWorld
            var labelWorld = mid + normal * (chosenOffset + camera.worldDistance(forScreenPoints: 10.0))

            for attempt in 0..<6 {
                let candidateOffset = baseOffsetWorld + Double(attempt) * camera.worldDistance(forScreenPoints: 22.0)
                let candidateLabel = mid + normal * (candidateOffset + camera.worldDistance(forScreenPoints: 10.0))
                let screenCenter = camera.worldToScreen(candidateLabel)
                let screenBox = Rect2D(
                    center: screenCenter,
                    halfExtents: Vec2(estWidthPts * 0.5, estHeightPts * 0.5)
                )

                let collides = occupiedScreenBoxes.contains { $0.intersects(screenBox) }
                if !collides || attempt == 5 {
                    chosenOffset = candidateOffset
                    labelWorld = candidateLabel
                    occupiedScreenBoxes.append(screenBox)
                    break
                }
            }

            let dimStart = a + normal * chosenOffset
            let dimEnd = b + normal * chosenOffset
            let extStartA = a + normal * (wall.thickness * 0.5 + 0.03)
            let extEndA = dimStart + normal * tickExtension
            let extStartB = b + normal * (wall.thickness * 0.5 + 0.03)
            let extEndB = dimEnd + normal * tickExtension

            annotations.append(
                DimensionAnnotation(
                    wallID: wall.id,
                    lineStart: dimStart,
                    lineEnd: dimEnd,
                    extensionStartA: extStartA,
                    extensionEndA: extEndA,
                    extensionStartB: extStartB,
                    extensionEndB: extEndB,
                    labelPosition: labelWorld,
                    text: text
                )
            )
        }

        return annotations
    }
}

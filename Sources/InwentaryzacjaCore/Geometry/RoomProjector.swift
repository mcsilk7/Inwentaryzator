import Foundation

/// Projects raw 3D LiDAR / RoomPlan surfaces onto a clean 2D `Room` floorplan.
public enum RoomProjector {
    public struct Options: Sendable, Hashable {
        /// Default wall thickness in meters when the 3D surface depth is zero or negligible.
        public var defaultWallThickness: Double
        /// Maximum distance in meters from an opening's 2D center to a wall for attachment.
        public var maxOpeningAttachmentDistance: Double
        /// If non-nil, snaps wall corners within this distance (meters) after projection.
        public var cornerSnapDistance: Double?

        public init(
            defaultWallThickness: Double = 0.15,
            maxOpeningAttachmentDistance: Double = 0.5,
            cornerSnapDistance: Double? = 0.25
        ) {
            self.defaultWallThickness = defaultWallThickness
            self.maxOpeningAttachmentDistance = maxOpeningAttachmentDistance
            self.cornerSnapDistance = cornerSnapDistance
        }
    }

    /// Converts a `RawRoomScan` (3D surfaces) into a 2D `Room`.
    public static func project(
        scan: RawRoomScan,
        options: Options = Options()
    ) -> Room {
        let wallSurfaces = scan.surfaces.filter { $0.category == .wall }
        let openingSurfaces = scan.surfaces.filter { $0.category != .wall }

        // Estimate floor Y elevation from the lowest wall bottom edge.
        let floorY: Double = wallSurfaces
            .map { $0.transform.translation.y - $0.dimensions.y * 0.5 }
            .min() ?? 0.0

        var walls: [Wall] = wallSurfaces.map { surface in
            let halfWidth = surface.dimensions.x * 0.5
            let start3D = surface.transform.transformPoint(Point3D(x: -halfWidth, y: 0, z: 0))
            let end3D = surface.transform.transformPoint(Point3D(x: halfWidth, y: 0, z: 0))
            let thickness = surface.dimensions.z > 0.01 ? surface.dimensions.z : options.defaultWallThickness

            return Wall(
                id: surface.id,
                start: start3D.projectedToFloor2D(),
                end: end3D.projectedToFloor2D(),
                thickness: thickness,
                height: surface.dimensions.y
            )
        }

        // Attach each 3D opening (door, window, doorway) to the nearest 2D wall segment.
        for surface in openingSurfaces {
            guard let kind = openingKind(for: surface.category), !walls.isEmpty else { continue }

            let center3D = surface.transform.translation
            let center2D = center3D.projectedToFloor2D()

            var bestWallIndex: Int?
            var bestProjection: Geometry2D.SegmentProjection?

            for (index, wall) in walls.enumerated() {
                let projection = Geometry2D.project(
                    point: center2D,
                    ontoSegmentStart: wall.start,
                    end: wall.end
                )
                if projection.distance <= options.maxOpeningAttachmentDistance {
                    if bestProjection == nil || projection.distance < bestProjection!.distance {
                        bestProjection = projection
                        bestWallIndex = index
                    }
                }
            }

            guard let wallIndex = bestWallIndex, let projection = bestProjection else { continue }

            let offset = projection.parameter * walls[wallIndex].length
            let bottomY = center3D.y - surface.dimensions.y * 0.5
            let sillHeight = max(0.0, bottomY - floorY)

            let opening = Opening(
                id: surface.id,
                kind: kind,
                offsetFromStart: offset,
                width: surface.dimensions.x,
                height: surface.dimensions.y,
                sillHeight: sillHeight
            )
            walls[wallIndex].openings.append(opening)
        }

        // Sort openings along each wall by offsetFromStart for deterministic output.
        for i in 0..<walls.count {
            walls[i].openings.sort { $0.offsetFromStart < $1.offsetFromStart }
        }

        if let snapDistance = options.cornerSnapDistance {
            walls = CornerSnapper.snap(walls: walls, maxSnapDistance: snapDistance)
        }

        return Room(name: scan.name, walls: walls)
    }

    private static func openingKind(for category: RawSurface3D.Category) -> Opening.Kind? {
        switch category {
        case .wall:
            return nil
        case .door:
            return .door
        case .window:
            return .window
        case .doorway:
            return .doorway
        }
    }
}

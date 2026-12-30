import Foundation

/// Planar Straight-Line Graph (PSLG) representing an architectural floorplan.
///
/// Walls connect topological `Vertex` nodes. Adding walls automatically splits existing walls
/// at T-junctions and X-crossings so that edges only meet at vertices, guaranteeing exact
/// half-edge cycle detection and clean wall mitering.
public struct CADGraph: Codable, Sendable, Hashable {
    public var vertices: [UUID: Vertex]
    public var walls: [UUID: Wall]
    public var openings: [UUID: Opening]
    public var rooms: [UUID: Room]
    public var symbols: [UUID: Symbol]
    public var photoPins: [UUID: PhotoPin]
    public var layers: [UUID: Layer]

    public init(
        vertices: [UUID: Vertex] = [:],
        walls: [UUID: Wall] = [:],
        openings: [UUID: Opening] = [:],
        rooms: [UUID: Room] = [:],
        symbols: [UUID: Symbol] = [:],
        photoPins: [UUID: PhotoPin] = [:],
        layers: [UUID: Layer]? = nil
    ) {
        self.vertices = vertices
        self.walls = walls
        self.openings = openings
        self.rooms = rooms
        self.symbols = symbols
        self.photoPins = photoPins
        if let layers {
            self.layers = layers
        } else {
            var dict: [UUID: Layer] = [:]
            for layer in Layer.defaultLayers() {
                dict[layer.id] = layer
            }
            self.layers = dict
        }
    }

    // MARK: - Queries

    public func wallEndpoints(_ wallID: UUID) -> (start: Vec2, end: Vec2)? {
        guard let wall = walls[wallID],
              let startV = vertices[wall.startVertexID],
              let endV = vertices[wall.endVertexID] else {
            return nil
        }
        return (startV.position, endV.position)
    }

    public func wallLength(_ wallID: UUID) -> Double {
        guard let (a, b) = wallEndpoints(wallID) else { return 0 }
        return a.distance(to: b)
    }

    public func wallDirection(_ wallID: UUID) -> Vec2 {
        guard let (a, b) = wallEndpoints(wallID) else { return .zero }
        return (b - a).normalized
    }

    public func wallsConnected(to vertexID: UUID) -> [Wall] {
        walls.values
            .filter { $0.startVertexID == vertexID || $0.endVertexID == vertexID }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    public func openings(onWall wallID: UUID) -> [Opening] {
        openings.values
            .filter { $0.wallID == wallID }
            .sorted { $0.offsetFromStart < $1.offsetFromStart }
    }

    public func isLayerVisible(_ layerID: UUID) -> Bool {
        layers[layerID]?.isVisible ?? true
    }

    public func isLayerLocked(_ layerID: UUID) -> Bool {
        layers[layerID]?.isLocked ?? false
    }

    public func boundingBox(padding: Double = 0) -> Rect2D? {
        var points: [Vec2] = vertices.values.map(\.position)
        points.append(contentsOf: symbols.values.map(\.position))
        points.append(contentsOf: photoPins.values.map(\.position))
        return Rect2D.enclosing(points, padding: padding)
    }

    // MARK: - Topological Mutations

    /// Returns an existing vertex within `mergeTolerance` meters, or inserts a new one.
    @discardableResult
    public mutating func findOrCreateVertex(
        at position: Vec2,
        mergeTolerance: Double = 0.02
    ) -> Vertex {
        var bestVertex: Vertex?
        var bestDist = mergeTolerance
        for vertex in vertices.values {
            let d = vertex.position.distance(to: position)
            if d <= bestDist {
                bestDist = d
                bestVertex = vertex
            }
        }
        if let bestVertex {
            return bestVertex
        }
        let created = Vertex(position: position)
        vertices[created.id] = created
        return created
    }

    /// Splits an existing wall at `point` (projected onto the wall interior),
    /// migrating any openings onto the resulting half-walls with preserved world offsets.
    @discardableResult
    public mutating func splitWall(
        _ wallID: UUID,
        at point: Vec2,
        endpointTolerance: Double = 0.02
    ) -> (vertex: Vertex, firstWall: Wall, secondWall: Wall)? {
        guard let wall = walls[wallID],
              let startV = vertices[wall.startVertexID],
              let endV = vertices[wall.endVertexID] else {
            return nil
        }

        let proj = GeometryMath.project(point: point, ontoSegmentStart: startV.position, end: endV.position)
        let len = startV.position.distance(to: endV.position)
        let splitDist = proj.t * len

        guard splitDist > endpointTolerance, (len - splitDist) > endpointTolerance else {
            return nil
        }

        let splitVertex = findOrCreateVertex(at: proj.closestPoint, mergeTolerance: endpointTolerance * 0.5)
        guard splitVertex.id != wall.startVertexID && splitVertex.id != wall.endVertexID else {
            return nil
        }

        walls.removeValue(forKey: wallID)

        let w1 = Wall(
            startVertexID: wall.startVertexID,
            endVertexID: splitVertex.id,
            thickness: wall.thickness,
            height: wall.height,
            isLoadBearing: wall.isLoadBearing,
            layerID: wall.layerID,
            materialName: wall.materialName
        )
        let w2 = Wall(
            startVertexID: splitVertex.id,
            endVertexID: wall.endVertexID,
            thickness: wall.thickness,
            height: wall.height,
            isLoadBearing: wall.isLoadBearing,
            layerID: wall.layerID,
            materialName: wall.materialName
        )

        walls[w1.id] = w1
        walls[w2.id] = w2

        // Migrate openings hosted on the split wall to whichever sub-wall contains their center.
        let hostedOpenings = openings(onWall: wallID)
        for var opening in hostedOpenings {
            if opening.offsetFromStart <= splitDist {
                opening.wallID = w1.id
            } else {
                opening.wallID = w2.id
                opening.offsetFromStart -= splitDist
            }
            openings[opening.id] = opening
        }

        return (splitVertex, w1, w2)
    }

    /// Inserts a wall from `start` to `end`, maintaining planar topology by:
    /// 1. Splitting any existing wall that `start` or `end` lands on (T-junction).
    /// 2. Splitting existing walls and the new wall at any interior crossing (X-junction).
    /// 3. Avoiding duplicate collinear edges between the same pair of vertices.
    @discardableResult
    public mutating func addWall(
        from start: Vec2,
        to end: Vec2,
        thickness: Double = 0.15,
        height: Double = 2.65,
        isLoadBearing: Bool = false,
        layerID: UUID = Layer.defaultWallsID,
        materialName: String = "Drywall",
        mergeTolerance: Double = 0.02,
        splitIntersections: Bool = true
    ) -> [Wall] {
        guard start.distance(to: end) > mergeTolerance else { return [] }

        if !splitIntersections {
            let vA = findOrCreateVertex(at: start, mergeTolerance: mergeTolerance)
            let vB = findOrCreateVertex(at: end, mergeTolerance: mergeTolerance)
            guard vA.id != vB.id else { return [] }
            if let existing = existingWall(between: vA.id, and: vB.id) {
                return [existing]
            }
            let wall = Wall(
                startVertexID: vA.id,
                endVertexID: vB.id,
                thickness: thickness,
                height: height,
                isLoadBearing: isLoadBearing,
                layerID: layerID,
                materialName: materialName
            )
            walls[wall.id] = wall
            return [wall]
        }

        // Step 1: Collect all split points along [start, end] (endpoints, T-junctions, X-crossings).
        struct SplitCandidate {
            let t: Double
            let point: Vec2
            let wallToSplit: UUID?
        }

        var splitPoints: [SplitCandidate] = [
            SplitCandidate(t: 0.0, point: start, wallToSplit: wallContainingInteriorPoint(start, tolerance: mergeTolerance)),
            SplitCandidate(t: 1.0, point: end, wallToSplit: wallContainingInteriorPoint(end, tolerance: mergeTolerance))
        ]

        let existingWallIDs = Array(walls.keys)
        for existingID in existingWallIDs {
            guard let (ea, eb) = wallEndpoints(existingID) else { continue }

            // Check strict crossing with existing wall.
            if let hit = GeometryMath.segmentIntersection(a1: start, a2: end, b1: ea, b2: eb, epsilon: 1e-7) {
                let dStart = hit.point.distance(to: start)
                let dEnd = hit.point.distance(to: end)
                if dStart > mergeTolerance && dEnd > mergeTolerance {
                    splitPoints.append(SplitCandidate(t: hit.t, point: hit.point, wallToSplit: existingID))
                } else {
                    // Existing wall is touched by start/end; ensure existing wall gets split if interior.
                    let existingLen = ea.distance(to: eb)
                    let uDist = hit.u * existingLen
                    if uDist > mergeTolerance && (existingLen - uDist) > mergeTolerance {
                        splitPoints.append(SplitCandidate(t: dStart <= dEnd ? 0.0 : 1.0, point: hit.point, wallToSplit: existingID))
                    }
                }
            }

            // Check if an existing vertex lies strictly inside the new wall segment.
            for candidateV in [ea, eb] {
                let proj = GeometryMath.project(point: candidateV, ontoSegmentStart: start, end: end)
                if proj.distance <= mergeTolerance && proj.t > 0.0 && proj.t < 1.0 {
                    let distFromEnds = min(candidateV.distance(to: start), candidateV.distance(to: end))
                    if distFromEnds > mergeTolerance {
                        splitPoints.append(SplitCandidate(t: proj.t, point: candidateV, wallToSplit: nil))
                    }
                }
            }
        }

        // Step 2: Split any existing walls touched in their interior.
        // Because splitting replaces a wall ID with two new IDs, locate the live wall at each point dynamically.
        for candidate in splitPoints where candidate.wallToSplit != nil {
            if let liveWallID = wallContainingInteriorPoint(candidate.point, tolerance: mergeTolerance) {
                splitWall(liveWallID, at: candidate.point, endpointTolerance: mergeTolerance)
            }
        }

        // Step 3: Sort and deduplicate split points along [start, end].
        splitPoints.sort { $0.t < $1.t }
        var orderedVertices: [Vertex] = []
        for sp in splitPoints {
            let v = findOrCreateVertex(at: sp.point, mergeTolerance: mergeTolerance)
            if orderedVertices.last?.id != v.id {
                orderedVertices.append(v)
            }
        }

        // Step 4: Create wall segments between consecutive ordered vertices.
        var createdWalls: [Wall] = []
        guard orderedVertices.count >= 2 else { return [] }
        for i in 0..<(orderedVertices.count - 1) {
            let vA = orderedVertices[i]
            let vB = orderedVertices[i + 1]
            guard vA.id != vB.id else { continue }
            if let existing = existingWall(between: vA.id, and: vB.id) {
                createdWalls.append(existing)
                continue
            }
            let wall = Wall(
                startVertexID: vA.id,
                endVertexID: vB.id,
                thickness: thickness,
                height: height,
                isLoadBearing: isLoadBearing,
                layerID: layerID,
                materialName: materialName
            )
            walls[wall.id] = wall
            createdWalls.append(wall)
        }

        return createdWalls
    }

    /// Removes a wall, its hosted openings, and optionally any vertices left with degree 0.
    public mutating func removeWall(_ wallID: UUID, pruneOrphanVertices: Bool = true) {
        guard let wall = walls.removeValue(forKey: wallID) else { return }

        let openingIDs = openings.values.filter { $0.wallID == wallID }.map(\.id)
        for oid in openingIDs {
            openings.removeValue(forKey: oid)
        }

        if pruneOrphanVertices {
            for vid in [wall.startVertexID, wall.endVertexID] {
                if wallsConnected(to: vid).isEmpty {
                    vertices.removeValue(forKey: vid)
                }
            }
        }
    }

    /// Moves a vertex to `newPosition` and clamps/adjusts hosted openings if a connected wall shrinks.
    public mutating func moveVertex(_ vertexID: UUID, to newPosition: Vec2) {
        guard var vertex = vertices[vertexID], !vertex.isPinned else { return }
        let oldPosition = vertex.position
        let connected = wallsConnected(to: vertexID)

        // Capture old directions & lengths for opening preservation when start vertex shifts.
        var oldMetrics: [UUID: (start: Vec2, dir: Vec2, len: Double)] = [:]
        for w in connected {
            if let (a, b) = wallEndpoints(w.id) {
                oldMetrics[w.id] = (a, (b - a).normalized, a.distance(to: b))
            }
        }

        vertex.position = newPosition
        vertices[vertexID] = vertex

        for w in connected {
            guard let old = oldMetrics[w.id] else { continue }
            let newLen = wallLength(w.id)
            let wallOpenings = openings(onWall: w.id)
            guard !wallOpenings.isEmpty else { continue }

            let shift = (w.startVertexID == vertexID) ? (newPosition - oldPosition).dot(old.dir) : 0.0
            for var opening in wallOpenings {
                let adjusted = opening.offsetFromStart - shift
                let halfW = opening.width * 0.5
                if newLen > opening.width {
                    opening.offsetFromStart = min(max(adjusted, halfW), newLen - halfW)
                } else {
                    opening.offsetFromStart = newLen * 0.5
                }
                openings[opening.id] = opening
            }
        }
    }

    /// Recomputes all closed rooms via half-edge cycle traversal, preserving custom room metadata
    /// (name, material, fillColor) for rooms whose centroid still falls inside a detected room.
    public mutating func rebuildRooms() {
        let previousRooms = Array(rooms.values)
        let detected = CycleDetector.detectRooms(in: self)

        var newRooms: [UUID: Room] = [:]
        var usedPrevIDs: Set<UUID> = []

        for (index, var room) in detected.enumerated() {
            if let match = previousRooms.first(where: { prev in
                !usedPrevIDs.contains(prev.id) &&
                GeometryMath.isPoint(prev.centroid, insidePolygon: room.boundaryPoints)
            }) {
                usedPrevIDs.insert(match.id)
                room.id = match.id
                room.name = match.name
                room.floorMaterial = match.floorMaterial
                room.fillColor = match.fillColor
                room.ceilingHeight = match.ceilingHeight
                room.layerID = match.layerID
            } else {
                room.name = "Room \(index + 1)"
            }
            newRooms[room.id] = room
        }

        rooms = newRooms
    }

    // MARK: - Helpers

    public func existingWall(between v1: UUID, and v2: UUID) -> Wall? {
        walls.values.first {
            ($0.startVertexID == v1 && $0.endVertexID == v2) ||
            ($0.startVertexID == v2 && $0.endVertexID == v1)
        }
    }

    private func wallContainingInteriorPoint(_ point: Vec2, tolerance: Double) -> UUID? {
        for (id, _) in walls {
            guard let (a, b) = wallEndpoints(id) else { continue }
            let proj = GeometryMath.project(point: point, ontoSegmentStart: a, end: b)
            guard proj.distance <= tolerance else { continue }
            let len = a.distance(to: b)
            let distAlong = proj.t * len
            if distAlong > tolerance && (len - distAlong) > tolerance {
                return id
            }
        }
        return nil
    }
}

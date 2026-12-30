import Foundation

/// Double-precision 2D Quadtree spatial index for fast hit-testing, viewport culling, and snapping.
public final class Quadtree<Element: Sendable & Hashable> {
    public struct Entry: Sendable, Hashable {
        public let element: Element
        public let bounds: Rect2D

        public init(element: Element, bounds: Rect2D) {
            self.element = element
            self.bounds = bounds
        }
    }

    private final class Node {
        let bounds: Rect2D
        let depth: Int
        var entries: [Entry] = []
        var children: [Node]? = nil

        init(bounds: Rect2D, depth: Int) {
            self.bounds = bounds
            self.depth = depth
        }
    }

    public let bounds: Rect2D
    public let capacity: Int
    public let maxDepth: Int

    private var root: Node

    public init(
        bounds: Rect2D = Rect2D(minX: -1000, minY: -1000, maxX: 1000, maxY: 1000),
        capacity: Int = 8,
        maxDepth: Int = 8
    ) {
        self.bounds = bounds
        self.capacity = max(1, capacity)
        self.maxDepth = max(1, maxDepth)
        self.root = Node(bounds: bounds, depth: 0)
    }

    public func clear() {
        root = Node(bounds: bounds, depth: 0)
    }

    /// Inserts an element with its bounding box.
    public func insert(_ element: Element, bounds elementBounds: Rect2D) {
        let entry = Entry(element: element, bounds: elementBounds)
        insert(entry, into: root)
    }

    /// Removes all occurrences of `element`.
    @discardableResult
    public func remove(_ element: Element) -> Bool {
        remove(element, from: root)
    }

    /// Returns all unique elements whose bounding boxes intersect `region`.
    public func query(in region: Rect2D) -> [Element] {
        var seen: Set<Element> = []
        var results: [Element] = []
        query(region: region, node: root, seen: &seen, results: &results)
        return results
    }

    /// Finds the nearest element to `point` within `maxDistance` using branch-and-bound pruning.
    public func nearest(
        to point: Vec2,
        maxDistance: Double,
        distance: (Element, Vec2) -> Double
    ) -> (element: Element, distance: Double)? {
        var bestElement: Element?
        var bestDist = maxDistance
        var visited: Set<Element> = []

        func search(_ node: Node) {
            guard node.bounds.distance(to: point) <= bestDist else { return }

            for entry in node.entries {
                guard entry.bounds.distance(to: point) <= bestDist else { continue }
                guard visited.insert(entry.element).inserted else { continue }
                let d = distance(entry.element, point)
                if d <= bestDist {
                    bestDist = d
                    bestElement = entry.element
                }
            }

            if let children = node.children {
                // Visit closer child quadrants first to tighten `bestDist` early.
                let ordered = children
                    .map { ($0, $0.bounds.distance(to: point)) }
                    .sorted { $0.1 < $1.1 }
                for (child, minChildDist) in ordered where minChildDist <= bestDist {
                    search(child)
                }
            }
        }

        search(root)
        if let bestElement {
            return (bestElement, bestDist)
        }
        return nil
    }

    // MARK: - Internal Operations

    private func insert(_ entry: Entry, into node: Node) {
        guard node.bounds.intersects(entry.bounds) else { return }

        if let children = node.children {
            for child in children where child.bounds.intersects(entry.bounds) {
                insert(entry, into: child)
            }
            return
        }

        node.entries.append(entry)

        if node.entries.count > capacity && node.depth < maxDepth {
            subdivide(node)
        }
    }

    private func subdivide(_ node: Node) {
        let midX = (node.bounds.minX + node.bounds.maxX) * 0.5
        let midY = (node.bounds.minY + node.bounds.maxY) * 0.5
        let nextDepth = node.depth + 1

        let nw = Node(bounds: Rect2D(minX: node.bounds.minX, minY: midY, maxX: midX, maxY: node.bounds.maxY), depth: nextDepth)
        let ne = Node(bounds: Rect2D(minX: midX, minY: midY, maxX: node.bounds.maxX, maxY: node.bounds.maxY), depth: nextDepth)
        let sw = Node(bounds: Rect2D(minX: node.bounds.minX, minY: node.bounds.minY, maxX: midX, maxY: midY), depth: nextDepth)
        let se = Node(bounds: Rect2D(minX: midX, minY: node.bounds.minY, maxX: node.bounds.maxX, maxY: midY), depth: nextDepth)
        let children = [nw, ne, sw, se]
        node.children = children

        let existing = node.entries
        node.entries.removeAll(keepingCapacity: false)

        for entry in existing {
            for child in children where child.bounds.intersects(entry.bounds) {
                insert(entry, into: child)
            }
        }
    }

    private func remove(_ element: Element, from node: Node) -> Bool {
        var removed = false
        let prevCount = node.entries.count
        node.entries.removeAll { $0.element == element }
        if node.entries.count != prevCount {
            removed = true
        }
        if let children = node.children {
            for child in children {
                if remove(element, from: child) {
                    removed = true
                }
            }
        }
        return removed
    }

    private func query(region: Rect2D, node: Node, seen: inout Set<Element>, results: inout [Element]) {
        guard node.bounds.intersects(region) else { return }

        for entry in node.entries where entry.bounds.intersects(region) {
            if seen.insert(entry.element).inserted {
                results.append(entry.element)
            }
        }

        if let children = node.children {
            for child in children {
                query(region: region, node: child, seen: &seen, results: &results)
            }
        }
    }
}

/// Typed spatial handle indexed in `CADSpatialIndex`.
public enum SpatialEntity: Sendable, Hashable {
    case vertex(UUID)
    case wall(UUID)
    case symbol(UUID)
    case photoPin(UUID)
}

/// Spatial index built from a `CADGraph` for O(log N) hit-testing and snapping queries.
public final class CADSpatialIndex {
    private let tree: Quadtree<SpatialEntity>

    public init(graph: CADGraph) {
        let bounds = graph.boundingBox(padding: 25.0)
            ?? Rect2D(minX: -100, minY: -100, maxX: 100, maxY: 100)
        self.tree = Quadtree<SpatialEntity>(bounds: bounds, capacity: 8, maxDepth: 8)
        rebuild(from: graph)
    }

    public func rebuild(from graph: CADGraph) {
        tree.clear()

        for vertex in graph.vertices.values {
            tree.insert(.vertex(vertex.id), bounds: Rect2D(point: vertex.position, radius: 0.01))
        }

        for wall in graph.walls.values {
            guard graph.isLayerVisible(wall.layerID),
                  let (a, b) = graph.wallEndpoints(wall.id) else { continue }
            tree.insert(
                .wall(wall.id),
                bounds: Rect2D(segmentStart: a, end: b, padding: wall.thickness * 0.5)
            )
        }

        for symbol in graph.symbols.values where graph.isLayerVisible(symbol.layerID) {
            let halfDiag = symbol.size.length * 0.5
            tree.insert(.symbol(symbol.id), bounds: Rect2D(point: symbol.position, radius: halfDiag))
        }

        for pin in graph.photoPins.values where graph.isLayerVisible(pin.layerID) {
            tree.insert(.photoPin(pin.id), bounds: Rect2D(point: pin.position, radius: 0.2))
        }
    }

    public func query(in rect: Rect2D) -> [SpatialEntity] {
        tree.query(in: rect)
    }

    /// Hit-tests the graph at `point` within `radius` meters, prioritizing vertices > pins > symbols > walls.
    public func hitTest(
        at point: Vec2,
        radius: Double,
        in graph: CADGraph
    ) -> SpatialEntity? {
        let candidates = tree.query(in: Rect2D(point: point, radius: radius))
        guard !candidates.isEmpty else { return nil }

        var bestVertex: (UUID, Double)?
        var bestPin: (UUID, Double)?
        var bestSymbol: (UUID, Double)?
        var bestWall: (UUID, Double)?

        for entity in candidates {
            switch entity {
            case .vertex(let id):
                if let v = graph.vertices[id] {
                    let d = v.position.distance(to: point)
                    if d <= radius && (bestVertex == nil || d < bestVertex!.1) {
                        bestVertex = (id, d)
                    }
                }
            case .photoPin(let id):
                if let pin = graph.photoPins[id] {
                    let d = pin.position.distance(to: point)
                    if d <= radius && (bestPin == nil || d < bestPin!.1) {
                        bestPin = (id, d)
                    }
                }
            case .symbol(let id):
                if let sym = graph.symbols[id] {
                    let hitR = max(radius, sym.size.length * 0.5)
                    let d = sym.position.distance(to: point)
                    if d <= hitR && (bestSymbol == nil || d < bestSymbol!.1) {
                        bestSymbol = (id, d)
                    }
                }
            case .wall(let id):
                if let wall = graph.walls[id], let (a, b) = graph.wallEndpoints(id) {
                    let proj = GeometryMath.project(point: point, ontoSegmentStart: a, end: b)
                    let hitR = max(radius, wall.thickness * 0.5)
                    if proj.distance <= hitR && (bestWall == nil || proj.distance < bestWall!.1) {
                        bestWall = (id, proj.distance)
                    }
                }
            }
        }

        if let v = bestVertex { return .vertex(v.0) }
        if let p = bestPin { return .photoPin(p.0) }
        if let s = bestSymbol { return .symbol(s.0) }
        if let w = bestWall { return .wall(w.0) }
        return nil
    }
}

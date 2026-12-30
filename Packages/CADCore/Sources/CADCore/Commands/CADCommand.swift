import Foundation

/// Serializable, reversible mutation on a `CADGraph`.
///
/// Every command captures the exact state needed to invert its mutation (including topological
/// splits at T/X intersections), guaranteeing deterministic Undo/Redo and JSON persistence.
public enum CADCommand: Codable, Sendable, Hashable {
    case addWall(
        start: Vec2,
        end: Vec2,
        thickness: Double,
        height: Double,
        isLoadBearing: Bool,
        layerID: UUID,
        materialName: String
    )
    case moveVertex(vertexID: UUID, from: Vec2, to: Vec2)
    case deleteWall(wallID: UUID)
    case updateWall(before: Wall, after: Wall)
    case addOpening(Opening)
    case updateOpening(before: Opening, after: Opening)
    case deleteOpening(Opening)
    case addSymbol(Symbol)
    case updateSymbol(before: Symbol, after: Symbol)
    case deleteSymbol(Symbol)
    case addPhotoPin(PhotoPin)
    case deletePhotoPin(PhotoPin)
    case updateRoom(before: Room, after: Room)
    case updateLayer(before: Layer, after: Layer)
    case compound(name: String, commands: [CADCommand])

    public var actionName: String {
        switch self {
        case .addWall: return "Add Wall"
        case .moveVertex: return "Move Corner"
        case .deleteWall: return "Delete Wall"
        case .updateWall: return "Update Wall"
        case .addOpening: return "Add Opening"
        case .updateOpening: return "Update Opening"
        case .deleteOpening: return "Delete Opening"
        case .addSymbol: return "Add Symbol"
        case .updateSymbol: return "Update Symbol"
        case .deleteSymbol: return "Delete Symbol"
        case .addPhotoPin: return "Add Photo Pin"
        case .deletePhotoPin: return "Delete Photo Pin"
        case .updateRoom: return "Update Room"
        case .updateLayer: return "Update Layer"
        case .compound(let name, _): return name
        }
    }

    /// Whether executing this command may alter wall topology and requires `rebuildRooms()`.
    public var affectsRoomTopology: Bool {
        switch self {
        case .addWall, .moveVertex, .deleteWall, .updateWall:
            return true
        case .compound(_, let commands):
            return commands.contains { $0.affectsRoomTopology }
        default:
            return false
        }
    }

    /// Applies the forward mutation to `graph`.
    public func apply(to graph: inout CADGraph) {
        switch self {
        case let .addWall(start, end, thickness, height, isLoadBearing, layerID, materialName):
            _ = graph.addWall(
                from: start,
                to: end,
                thickness: thickness,
                height: height,
                isLoadBearing: isLoadBearing,
                layerID: layerID,
                materialName: materialName
            )

        case let .moveVertex(vertexID, _, to):
            graph.moveVertex(vertexID, to: to)

        case let .deleteWall(wallID):
            graph.removeWall(wallID, pruneOrphanVertices: true)

        case let .updateWall(_, after):
            graph.walls[after.id] = after

        case let .addOpening(opening):
            graph.openings[opening.id] = opening

        case let .updateOpening(_, after):
            graph.openings[after.id] = after

        case let .deleteOpening(opening):
            graph.openings.removeValue(forKey: opening.id)

        case let .addSymbol(symbol):
            graph.symbols[symbol.id] = symbol

        case let .updateSymbol(_, after):
            graph.symbols[after.id] = after

        case let .deleteSymbol(symbol):
            graph.symbols.removeValue(forKey: symbol.id)

        case let .addPhotoPin(pin):
            graph.photoPins[pin.id] = pin

        case let .deletePhotoPin(pin):
            graph.photoPins.removeValue(forKey: pin.id)

        case let .updateRoom(_, after):
            graph.rooms[after.id] = after

        case let .updateLayer(_, after):
            graph.layers[after.id] = after

        case let .compound(_, commands):
            for cmd in commands {
                cmd.apply(to: &graph)
            }
        }
    }
}

/// A recorded command entry storing exact before/after diffs so Undo/Redo is 100% lossless
/// even across complex topological wall splits and room re-detection.
public struct ExecutedCommandEntry: Codable, Sendable, Hashable {
    public let command: CADCommand
    /// Exact topological delta captured at execution time for lossless reversal.
    public let beforeGraph: CADGraph
    public let afterGraph: CADGraph

    public init(command: CADCommand, beforeGraph: CADGraph, afterGraph: CADGraph) {
        self.command = command
        self.beforeGraph = beforeGraph
        self.afterGraph = afterGraph
    }
}

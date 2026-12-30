import Foundation

/// Serializable Undo/Redo command manager for `CADGraph`.
///
/// Guarantees exact reversal of every command (including T-junction splits, opening migrations,
/// and room re-detection) with configurable history depth.
public struct CommandStack: Codable, Sendable, Hashable {
    public var maxHistoryDepth: Int
    public private(set) var undoEntries: [ExecutedCommandEntry]
    public private(set) var redoEntries: [ExecutedCommandEntry]

    public init(maxHistoryDepth: Int = 100) {
        self.maxHistoryDepth = max(1, maxHistoryDepth)
        self.undoEntries = []
        self.redoEntries = []
    }

    public var canUndo: Bool { !undoEntries.isEmpty }
    public var canRedo: Bool { !redoEntries.isEmpty }
    public var undoCount: Int { undoEntries.count }
    public var redoCount: Int { redoEntries.count }
    public var undoActionName: String? { undoEntries.last?.command.actionName }
    public var redoActionName: String? { redoEntries.last?.command.actionName }

    /// Executes `command` against `graph`, updates rooms if topology changed, and records undo history.
    public mutating func execute(_ command: CADCommand, on graph: inout CADGraph) {
        let before = graph
        command.apply(to: &graph)
        if command.affectsRoomTopology {
            graph.rebuildRooms()
        }
        let after = graph

        guard before != after else { return }

        undoEntries.append(ExecutedCommandEntry(command: command, beforeGraph: before, afterGraph: after))
        if undoEntries.count > maxHistoryDepth {
            undoEntries.removeFirst(undoEntries.count - maxHistoryDepth)
        }
        redoEntries.removeAll(keepingCapacity: false)
    }

    /// Reverts the most recent command and pushes it onto the redo stack.
    @discardableResult
    public mutating func undo(on graph: inout CADGraph) -> Bool {
        guard let entry = undoEntries.popLast() else { return false }
        graph = entry.beforeGraph
        redoEntries.append(entry)
        return true
    }

    /// Re-applies the most recently undone command and pushes it back onto the undo stack.
    @discardableResult
    public mutating func redo(on graph: inout CADGraph) -> Bool {
        guard let entry = redoEntries.popLast() else { return false }
        graph = entry.afterGraph
        undoEntries.append(entry)
        return true
    }

    public mutating func clear() {
        undoEntries.removeAll(keepingCapacity: false)
        redoEntries.removeAll(keepingCapacity: false)
    }
}

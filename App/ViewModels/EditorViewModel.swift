import Foundation
import SwiftUI
import CADCore
import CADRenderer
import CADScanner
import CADExport

/// Central state controller for the CAD floorplan editor, bridging `CADCore`, `CADRenderer`, `CADScanner`, and `CADExport`.
@MainActor
final class EditorViewModel: ObservableObject {
    @Published var document: CADDocument
    @Published var commandStack: CommandStack
    @Published var camera: Camera2D
    @Published var activeTool: ViewportTool = .select
    @Published var selectedWallID: UUID?
    @Published var selectedVertexID: UUID?
    @Published var selectedSymbolID: UUID?
    @Published var selectedPhotoPinID: UUID?
    @Published var loupeState: MagnifierLoupeState?
    @Published var previewState: DrawingPreviewState = DrawingPreviewState()
    @Published var snapOptions: SnapOptions = SnapOptions()
    @Published var pencilOnlyDrawing: Bool = false
    @Published var showDimensions: Bool = true
    @Published var defaultWallThickness: Double = 0.15
    @Published var selectedSymbolKind: Symbol.Kind = .powerOutlet
    @Published var lastError: String?

    let store: ProjectBundleStore
    private let onDidSave: ((CADDocument) -> Void)?

    init(
        document: CADDocument,
        commandStack: CommandStack = CommandStack(),
        store: ProjectBundleStore = ProjectBundleStore(),
        onDidSave: ((CADDocument) -> Void)? = nil
    ) {
        self.document = document
        self.commandStack = commandStack
        self.store = store
        self.onDidSave = onDidSave
        var cam = Camera2D(center: .zero, pointsPerMeter: 75.0, viewportSize: Vec2(800, 600))
        if let bounds = document.graph.boundingBox(padding: 0.8) {
            cam.fit(worldBounds: bounds, paddingPoints: 60)
        }
        self.camera = cam
    }

    var canUndo: Bool { commandStack.canUndo }
    var canRedo: Bool { commandStack.canRedo }

    var takeoffSummary: TakeoffSummary {
        TakeoffEngine.calculate(graph: document.graph, catalog: document.pricingCatalog)
    }

    // MARK: - Command Execution & Undo/Redo

    func execute(_ command: CADCommand) {
        commandStack.execute(command, on: &document.graph)
        persist()
    }

    func undo() {
        if commandStack.undo(on: &document.graph) {
            clearSelectionIfMissing()
            persist()
        }
    }

    func redo() {
        if commandStack.redo(on: &document.graph) {
            clearSelectionIfMissing()
            persist()
        }
    }

    func fitToScreen() {
        if let bounds = document.graph.boundingBox(padding: 0.8) {
            camera.fit(worldBounds: bounds, paddingPoints: 64)
        } else {
            camera.center = .zero
            camera.pointsPerMeter = 80.0
        }
    }

    // MARK: - Editing Actions

    func placeOpening(onWall wallID: UUID, offsetFromStart: Double, kind: Opening.Kind) {
        let isDoor = (kind == .singleDoor || kind == .doubleDoor || kind == .slidingDoor)
        let opening = Opening(
            wallID: wallID,
            kind: kind,
            offsetFromStart: offsetFromStart,
            width: isDoor ? 0.90 : 1.40,
            height: isDoor ? 2.05 : 1.40,
            sillHeight: isDoor ? 0.0 : 0.85
        )
        execute(.addOpening(opening))
    }

    func placeSymbol(at position: Vec2) {
        let symbol = Symbol(kind: selectedSymbolKind, position: position)
        execute(.addSymbol(symbol))
        selectedSymbolID = symbol.id
    }

    func placePhotoPin(at position: Vec2, headingRadians: Double = 0, note: String = "") {
        let pin = PhotoPin(position: position, headingRadians: headingRadians, imageFilename: "", note: note)
        execute(.addPhotoPin(pin))
        selectedPhotoPinID = pin.id
    }

    func attachPhoto(data: Data, toPinID pinID: UUID) {
        guard let existing = document.graph.photoPins[pinID] else { return }
        do {
            let filename = try store.savePhoto(data: data, forProjectID: document.id)
            var updated = existing
            updated.imageFilename = filename
            execute(.compound(name: "Attach Photo", commands: [
                .deletePhotoPin(existing),
                .addPhotoPin(updated)
            ]))
        } catch {
            lastError = error.localizedDescription
        }
    }

    func loadPhoto(for pin: PhotoPin) -> Data? {
        guard !pin.imageFilename.isEmpty else { return nil }
        return try? store.loadPhoto(filename: pin.imageFilename, forProjectID: document.id)
    }

    func applyScannedGraph(_ scanned: CADGraph) {
        document.graph = scanned
        commandStack.clear()
        clearSelectionIfMissing()
        fitToScreen()
        persist()
    }

    func deleteSelected() {
        if let wid = selectedWallID {
            execute(.deleteWall(wallID: wid))
            selectedWallID = nil
        } else if let sid = selectedSymbolID, let sym = document.graph.symbols[sid] {
            execute(.deleteSymbol(sym))
            selectedSymbolID = nil
        } else if let pid = selectedPhotoPinID, let pin = document.graph.photoPins[pid] {
            execute(.deletePhotoPin(pin))
            selectedPhotoPinID = nil
        }
    }

    func persist() {
        document.modifiedAt = Date()
        do {
            try store.save(document: document, commandStack: commandStack)
            onDidSave?(document)
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Exports

    private func tempFileURL(extension ext: String) -> URL {
        let safe = document.name
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "/", with: "-")
        return FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).\(ext)")
    }

    func exportDXFURL() -> URL? {
        let url = tempFileURL(extension: "dxf")
        let data = DXFExporter.exportData(graph: document.graph, options: .init(unitSystem: document.unitSystem))
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func exportPDFURL(paper: PDFExporter.PaperFormat = .a4Landscape, scale: PDFExporter.DrawingScale = .fixed(denominator: 50)) -> URL? {
        let url = tempFileURL(extension: "pdf")
        let data = PDFExporter.export(
            document: document,
            options: .init(paper: paper, scale: scale, unitSystem: document.unitSystem)
        )
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func exportBOMCSVURL() -> URL? {
        let url = tempFileURL(extension: "csv")
        let data = BOMExporter.exportCSVData(summary: takeoffSummary, projectName: document.name)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func exportUSDZURL() -> URL? {
        let url = tempFileURL(extension: "usdz")
        do {
            try USDZExporter.export(graph: document.graph, to: url)
            return url
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    private func clearSelectionIfMissing() {
        if let wid = selectedWallID, document.graph.walls[wid] == nil { selectedWallID = nil }
        if let vid = selectedVertexID, document.graph.vertices[vid] == nil { selectedVertexID = nil }
        if let sid = selectedSymbolID, document.graph.symbols[sid] == nil { selectedSymbolID = nil }
        if let pid = selectedPhotoPinID, document.graph.photoPins[pid] == nil { selectedPhotoPinID = nil }
    }
}

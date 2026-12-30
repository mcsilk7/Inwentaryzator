import SwiftUI
import PhotosUI
import CADCore
import CADRenderer
import CADScanner
import CADExport

/// Primary ArcSite-like 2D CAD workspace backed by the 120 FPS Metal `MTKView` viewport.
struct CADEditorView: View {
    @ObservedObject var viewModel: EditorViewModel

    @State private var showingScanner = false
    @State private var showingLayers = false
    @State private var showingTakeoffs = false
    @State private var showing3DPreview = false
    @State private var showingSymbolPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?

    var body: some View {
        ZStack {
            // 1. Full-bleed 120 FPS Metal CAD Viewport (never SwiftUI Canvas).
            MetalViewportView(
                graph: $viewModel.document.graph,
                camera: $viewModel.camera,
                activeTool: $viewModel.activeTool,
                selectedWallID: $viewModel.selectedWallID,
                selectedVertexID: $viewModel.selectedVertexID,
                selectedSymbolID: $viewModel.selectedSymbolID,
                selectedPhotoPinID: $viewModel.selectedPhotoPinID,
                loupeState: $viewModel.loupeState,
                previewState: $viewModel.previewState,
                unitSystem: viewModel.document.unitSystem,
                snapOptions: viewModel.snapOptions,
                pencilOnlyDrawing: viewModel.pencilOnlyDrawing,
                defaultWallThickness: viewModel.defaultWallThickness,
                showDimensions: viewModel.showDimensions,
                onCommitCommand: { cmd in viewModel.execute(cmd) },
                onPlaceOpening: { wallID, offset, kind in
                    viewModel.placeOpening(onWall: wallID, offsetFromStart: offset, kind: kind)
                },
                onPlaceSymbol: { pos in
                    viewModel.placeSymbol(at: pos)
                },
                onPlacePhotoPin: { pos in
                    viewModel.placePhotoPin(at: pos)
                }
            )
            .ignoresSafeArea(edges: .bottom)

            // 2. Precision Magnifier Loupe overlay during wall drawing / vertex dragging.
            if let loupe = viewModel.loupeState {
                MagnifierLoupeView(
                    state: loupe,
                    graph: viewModel.document.graph,
                    camera: viewModel.camera,
                    preview: viewModel.previewState
                )
            }

            // 3. Floating Tool Palette (left) & Inspector Panel (bottom-right).
            VStack {
                HStack(alignment: .top) {
                    toolPalette
                    Spacer()
                    if hasSelection {
                        inspectorPanel
                            .frame(maxWidth: 280)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)

                Spacer()

                statusFooter
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }
        }
        .navigationTitle(viewModel.document.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Button {
                    viewModel.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!viewModel.canUndo)
                .keyboardShortcut("z", modifiers: [.command])

                Button {
                    viewModel.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!viewModel.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    viewModel.fitToScreen()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .keyboardShortcut("0", modifiers: [.command])

                Button {
                    showingScanner = true
                } label: {
                    Image(systemName: "camera.metering.matrix")
                }

                Button {
                    showing3DPreview = true
                } label: {
                    Image(systemName: "cube.transparent")
                }

                Button {
                    showingLayers = true
                } label: {
                    Image(systemName: "square.3.layers.3d")
                }

                Button {
                    showingTakeoffs = true
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                }

                exportMenu
            }
        }
        .fullScreenCover(isPresented: $showingScanner) {
            MultiRoomScannerView { scannedGraph in
                viewModel.applyScannedGraph(scannedGraph)
            }
        }
        .sheet(isPresented: $showingLayers) {
            LayersSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $showingTakeoffs) {
            TakeoffSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $showing3DPreview) {
            Preview3DView(viewModel: viewModel)
        }
        .sheet(isPresented: $showingSymbolPicker) {
            symbolPickerSheet
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem, let pinID = viewModel.selectedPhotoPinID else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    viewModel.attachPhoto(data: data, toPinID: pinID)
                }
            }
        }
    }

    // MARK: - Tool Palette

    private var toolPalette: some View {
        VStack(spacing: 6) {
            toolButton(.select, icon: "cursorarrow", label: "Zaznacz", key: "v")
            toolButton(.drawWall, icon: "pencil.and.ruler", label: "Ściana", key: "w")
            toolButton(.door, icon: "door.left.hand.open", label: "Drzwi", key: "d")
            toolButton(.window, icon: "window.vertical.open", label: "Okno", key: "n")
            Button {
                viewModel.activeTool = .symbol
                showingSymbolPicker = true
            } label: {
                Image(systemName: "bolt.circle")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(viewModel.activeTool == .symbol ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(viewModel.activeTool == .symbol ? .white : .primary)
            }
            .keyboardShortcut("s", modifiers: [])
            toolButton(.photoPin, icon: "camera.pin", label: "Zdjęcie", key: "p")
            toolButton(.measure, icon: "ruler", label: "Wymiar", key: "m")

            Divider().frame(width: 28)

            Button {
                viewModel.pencilOnlyDrawing.toggle()
            } label: {
                Image(systemName: viewModel.pencilOnlyDrawing ? "applepencil" : "hand.draw")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 36)
                    .foregroundStyle(viewModel.pencilOnlyDrawing ? Color.accentColor : .secondary)
            }
        }
        .padding(6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    private func toolButton(_ tool: ViewportTool, icon: String, label: String, key: KeyEquivalent) -> some View {
        let isActive = viewModel.activeTool == tool
        return Button {
            viewModel.activeTool = tool
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .frame(width: 40, height: 40)
                .background(isActive ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(isActive ? .white : .primary)
        }
        .accessibilityLabel(label)
        .keyboardShortcut(key, modifiers: [])
    }

    // MARK: - Contextual Property Inspector

    private var hasSelection: Bool {
        viewModel.selectedWallID != nil || viewModel.selectedSymbolID != nil || viewModel.selectedPhotoPinID != nil
    }

    @ViewBuilder
    private var inspectorPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let wallID = viewModel.selectedWallID, let wall = viewModel.document.graph.walls[wallID] {
                let len = viewModel.document.graph.wallLength(wallID)
                Text("Ściana (\(viewModel.document.unitSystem.formatLength(len)))")
                    .font(.subheadline.bold())

                HStack {
                    Text("Grubość")
                    Spacer()
                    Text(String(format: "%.0f cm", wall.thickness * 100))
                        .monospacedDigit()
                }
                .font(.caption)
                Slider(
                    value: Binding(
                        get: { wall.thickness },
                        set: { newVal in
                            var updated = wall
                            updated.thickness = newVal
                            viewModel.execute(.updateWall(before: wall, after: updated))
                        }
                    ),
                    in: 0.08...0.45,
                    step: 0.01
                )

                HStack {
                    Text("Wysokość")
                    Spacer()
                    Text(String(format: "%.2f m", wall.height))
                        .monospacedDigit()
                }
                .font(.caption)
                Slider(
                    value: Binding(
                        get: { wall.height },
                        set: { newVal in
                            var updated = wall
                            updated.height = newVal
                            viewModel.execute(.updateWall(before: wall, after: updated))
                        }
                    ),
                    in: 2.0...4.5,
                    step: 0.05
                )

                Toggle("Nośna", isOn: Binding(
                    get: { wall.isLoadBearing },
                    set: { newVal in
                        var updated = wall
                        updated.isLoadBearing = newVal
                        viewModel.execute(.updateWall(before: wall, after: updated))
                    }
                ))
                .font(.caption)

                Button(role: .destructive) {
                    viewModel.deleteSelected()
                } label: {
                    Label("Usuń ścianę", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else if let symID = viewModel.selectedSymbolID, let sym = viewModel.document.graph.symbols[symID] {
                Text("Symbol: \(sym.kind.rawValue)")
                    .font(.subheadline.bold())

                HStack {
                    Button("Obróć +15°") {
                        var updated = sym
                        updated.rotationRadians += 15.0 * .pi / 180.0
                        viewModel.execute(.updateSymbol(before: sym, after: updated))
                    }
                    .buttonStyle(.bordered)

                    Button("Obróć +90°") {
                        var updated = sym
                        updated.rotationRadians += .pi * 0.5
                        viewModel.execute(.updateSymbol(before: sym, after: updated))
                    }
                    .buttonStyle(.bordered)
                }
                .font(.caption)

                Button(role: .destructive) {
                    viewModel.deleteSelected()
                } label: {
                    Label("Usuń symbol", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            } else if let pinID = viewModel.selectedPhotoPinID, let pin = viewModel.document.graph.photoPins[pinID] {
                Text("Pinezka zdjęciowa")
                    .font(.subheadline.bold())

                if let data = viewModel.loadPhoto(for: pin), let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Label(pin.imageFilename.isEmpty ? "Dodaj zdjęcie" : "Zmień zdjęcie", systemImage: "photo")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .font(.caption)

                Button(role: .destructive) {
                    viewModel.deleteSelected()
                } label: {
                    Label("Usuń pinezkę", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
    }

    // MARK: - Footer & Export Menu

    private var statusFooter: some View {
        let totalArea = viewModel.document.graph.rooms.values.reduce(0.0) { $0 + $1.area }
        return HStack(spacing: 14) {
            Text(String(format: "Powierzchnia: %.2f m²", totalArea))
                .font(.caption.bold().monospacedDigit())
            Text("Pokoje: \(viewModel.document.graph.rooms.count)")
                .font(.caption)
            Text("Ściany: \(viewModel.document.graph.walls.count)")
                .font(.caption)
            Spacer()
            Picker("Jednostki", selection: $viewModel.document.unitSystem) {
                ForEach(UnitSystem.allCases, id: \.self) { u in
                    Text(u.suffix).tag(u)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 150)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var exportMenu: some View {
        Menu {
            if let pdf50 = viewModel.exportPDFURL(paper: .a4Landscape, scale: .fixed(denominator: 50)) {
                ShareLink(item: pdf50) {
                    Label("PDF A4 (1:50)", systemImage: "doc.richtext")
                }
            }
            if let pdf100 = viewModel.exportPDFURL(paper: .a3Landscape, scale: .fixed(denominator: 100)) {
                ShareLink(item: pdf100) {
                    Label("PDF A3 (1:100)", systemImage: "doc.richtext")
                }
            }
            if let dxf = viewModel.exportDXFURL() {
                ShareLink(item: dxf) {
                    Label("AutoCAD DXF", systemImage: "square.and.arrow.up")
                }
            }
            if let csv = viewModel.exportBOMCSVURL() {
                ShareLink(item: csv) {
                    Label("Kosztorys CSV", systemImage: "tablecells")
                }
            }
            if let usdz = viewModel.exportUSDZURL() {
                ShareLink(item: usdz) {
                    Label("Model 3D USDZ", systemImage: "cube")
                }
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
    }

    private var symbolPickerSheet: some View {
        NavigationStack {
            List {
                ForEach(Symbol.Category.allCases, id: \.self) { category in
                    Section(category.rawValue.capitalized) {
                        ForEach(Symbol.Kind.allCases.filter { $0.category == category }, id: \.self) { kind in
                            Button {
                                viewModel.selectedSymbolKind = kind
                                viewModel.activeTool = .symbol
                                showingSymbolPicker = false
                            } label: {
                                HStack {
                                    Text(kind.rawValue)
                                    Spacer()
                                    if viewModel.selectedSymbolKind == kind {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Biblioteka symboli")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Gotowe") { showingSymbolPicker = false }
                }
            }
        }
    }
}

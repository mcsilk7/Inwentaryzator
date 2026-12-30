#if canImport(SwiftUI) && canImport(MetalKit) && canImport(UIKit) && os(iOS)
import SwiftUI
import MetalKit
import UIKit
import CADCore

/// Active editor tool controlling how finger and Apple Pencil gestures interact with the viewport.
public enum ViewportTool: String, CaseIterable, Sendable, Hashable {
    case select
    case drawWall
    case door
    case window
    case symbol
    case photoPin
    case measure
}

/// Active magnifier loupe state displayed above the user's touch during precision drawing or vertex dragging.
public struct MagnifierLoupeState: Sendable, Hashable {
    public var screenPoint: Vec2
    public var worldPoint: Vec2
    public var snapKind: SnapKind
    public var lengthText: String?

    public init(screenPoint: Vec2, worldPoint: Vec2, snapKind: SnapKind, lengthText: String? = nil) {
        self.screenPoint = screenPoint
        self.worldPoint = worldPoint
        self.snapKind = snapKind
        self.lengthText = lengthText
    }
}

/// Precision floating magnifier loupe showing zoomed vector geometry, crosshair, and snap readout.
public struct MagnifierLoupeView: View {
    public let state: MagnifierLoupeState
    public let graph: CADGraph
    public let camera: Camera2D
    public let preview: DrawingPreviewState

    private let diameter: CGFloat = 124
    private let magnification: Double = 2.5

    public init(
        state: MagnifierLoupeState,
        graph: CADGraph,
        camera: Camera2D,
        preview: DrawingPreviewState
    ) {
        self.state = state
        self.graph = graph
        self.camera = camera
        self.preview = preview
    }

    public var body: some View {
        let loupeX = max(diameter * 0.6, min(CGFloat(state.screenPoint.x), CGFloat(camera.viewportSize.x) - diameter * 0.6))
        let loupeY = max(diameter * 0.65, CGFloat(state.screenPoint.y) - diameter * 0.95)

        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(Color(uiColor: .systemBackground))
                    .frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 4)

                // Zoomed crisp vector preview inside the circular loupe.
                Canvas { ctx, size in
                    var loupeCam = Camera2D(
                        center: state.worldPoint,
                        pointsPerMeter: camera.pointsPerMeter * magnification,
                        viewportSize: Vec2(Double(size.width), Double(size.height))
                    )
                    _ = loupeCam

                    func toLocal(_ p: Vec2) -> CGPoint {
                        let s = loupeCam.worldToScreen(p)
                        return CGPoint(x: s.x, y: s.y)
                    }

                    // Draw nearby walls.
                    for wall in graph.walls.values where graph.isLayerVisible(wall.layerID) {
                        guard let (a, b) = graph.wallEndpoints(wall.id) else { continue }
                        var path = Path()
                        path.move(to: toLocal(a))
                        path.addLine(to: toLocal(b))
                        ctx.stroke(
                            path,
                            with: .color(.primary.opacity(0.8)),
                            lineWidth: max(CGFloat(wall.thickness * loupeCam.pointsPerMeter), 2.5)
                        )
                    }

                    // Draw preview wall line if active.
                    if let start = preview.startPoint {
                        var previewPath = Path()
                        previewPath.move(to: toLocal(start))
                        previewPath.addLine(to: toLocal(state.worldPoint))
                        ctx.stroke(previewPath, with: .color(.blue), lineWidth: 3)
                    }

                    // Crosshair at exact snapped center.
                    let cx = size.width * 0.5
                    let cy = size.height * 0.5
                    var cross = Path()
                    cross.move(to: CGPoint(x: cx - 14, y: cy))
                    cross.addLine(to: CGPoint(x: cx + 14, y: cy))
                    cross.move(to: CGPoint(x: cx, y: cy - 14))
                    cross.addLine(to: CGPoint(x: cx, y: cy + 14))
                    ctx.stroke(cross, with: .color(.teal), lineWidth: 1.4)
                }
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.accentColor, lineWidth: 2.5))
            }

            if let text = badgeText {
                Text(text)
                    .font(.caption2.monospacedDigit().bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .position(x: loupeX, y: loupeY)
        .allowsHitTesting(false)
    }

    private var badgeText: String? {
        let snapLabel: String? = {
            switch state.snapKind {
            case .endpoint: return "Endpoint"
            case .intersection: return "Intersect"
            case .midpoint: return "Midpoint"
            case .perpendicular: return "90° Perp"
            case .extensionLine: return "Extend"
            case .angleLock: return "Angle"
            case .grid: return "Grid"
            case .none: return nil
            }
        }()

        switch (state.lengthText, snapLabel) {
        case let (len?, snap?): return "\(len) • \(snap)"
        case let (len?, nil): return len
        case let (nil, snap?): return snap
        case (nil, nil): return nil
        }
    }
}

/// Custom `MTKView` subclass forwarding raw touch events so Apple Pencil vs Finger
/// interaction is handled with zero latency alongside pan/pinch gestures.
final class CADMTKView: MTKView {
    var onPencilOrDrawBegan: ((CGPoint, Bool) -> Void)?
    var onPencilOrDrawMoved: ((CGPoint, Bool) -> Void)?
    var onPencilOrDrawEnded: ((CGPoint, Bool) -> Void)?
    var onPencilOrDrawCancelled: (() -> Void)?
    var shouldInterceptDirectTouchForDrawing: (() -> Bool)?

    private var activeDrawingTouch: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first {
            let isPencil = (touch.type == .pencil)
            if isPencil || (touches.count == 1 && (event?.allTouches?.count ?? 1) == 1 && (shouldInterceptDirectTouchForDrawing?() ?? false)) {
                activeDrawingTouch = touch
                onPencilOrDrawBegan?(touch.location(in: self), isPencil)
                return
            }
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let active = activeDrawingTouch, touches.contains(active) {
            onPencilOrDrawMoved?(active.location(in: self), active.type == .pencil)
            return
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let active = activeDrawingTouch, touches.contains(active) {
            onPencilOrDrawEnded?(active.location(in: self), active.type == .pencil)
            activeDrawingTouch = nil
            return
        }
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let active = activeDrawingTouch, touches.contains(active) {
            activeDrawingTouch = nil
            onPencilOrDrawCancelled?()
            return
        }
        super.touchesCancelled(touches, with: event)
    }
}

/// SwiftUI `UIViewRepresentable` hosting the 120 FPS Metal CAD viewport (`MTKView`)
/// with Apple Pencil vs Finger separation, snapping, live wall drawing, and Magnifier Loupe.
public struct MetalViewportView: UIViewRepresentable {
    @Binding public var graph: CADGraph
    @Binding public var camera: Camera2D
    @Binding public var activeTool: ViewportTool
    @Binding public var selectedWallID: UUID?
    @Binding public var selectedVertexID: UUID?
    @Binding public var selectedSymbolID: UUID?
    @Binding public var selectedPhotoPinID: UUID?
    @Binding public var loupeState: MagnifierLoupeState?
    @Binding public var previewState: DrawingPreviewState

    public var unitSystem: UnitSystem
    public var snapOptions: SnapOptions
    public var pencilOnlyDrawing: Bool
    public var defaultWallThickness: Double
    public var showDimensions: Bool
    public var onCommitCommand: (CADCommand) -> Void
    public var onPlaceOpening: ((UUID, Double, Opening.Kind) -> Void)?
    public var onPlaceSymbol: ((Vec2) -> Void)?
    public var onPlacePhotoPin: ((Vec2) -> Void)?

    public init(
        graph: Binding<CADGraph>,
        camera: Binding<Camera2D>,
        activeTool: Binding<ViewportTool>,
        selectedWallID: Binding<UUID?>,
        selectedVertexID: Binding<UUID?>,
        selectedSymbolID: Binding<UUID?>,
        selectedPhotoPinID: Binding<UUID?>,
        loupeState: Binding<MagnifierLoupeState?>,
        previewState: Binding<DrawingPreviewState>,
        unitSystem: UnitSystem = .meters,
        snapOptions: SnapOptions = SnapOptions(),
        pencilOnlyDrawing: Bool = false,
        defaultWallThickness: Double = 0.15,
        showDimensions: Bool = true,
        onCommitCommand: @escaping (CADCommand) -> Void,
        onPlaceOpening: ((UUID, Double, Opening.Kind) -> Void)? = nil,
        onPlaceSymbol: ((Vec2) -> Void)? = nil,
        onPlacePhotoPin: ((Vec2) -> Void)? = nil
    ) {
        self._graph = graph
        self._camera = camera
        self._activeTool = activeTool
        self._selectedWallID = selectedWallID
        self._selectedVertexID = selectedVertexID
        self._selectedSymbolID = selectedSymbolID
        self._selectedPhotoPinID = selectedPhotoPinID
        self._loupeState = loupeState
        self._previewState = previewState
        self.unitSystem = unitSystem
        self.snapOptions = snapOptions
        self.pencilOnlyDrawing = pencilOnlyDrawing
        self.defaultWallThickness = defaultWallThickness
        self.showDimensions = showDimensions
        self.onCommitCommand = onCommitCommand
        self.onPlaceOpening = onPlaceOpening
        self.onPlaceSymbol = onPlaceSymbol
        self.onPlacePhotoPin = onPlacePhotoPin
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> MTKView {
        let mtkView = CADMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        mtkView.isMultipleTouchEnabled = true

        if let renderer = CADMetalRenderer(mtkView: mtkView, initialCamera: camera) {
            renderer.graph = graph
            renderer.unitSystem = unitSystem
            renderer.showDimensions = showDimensions
            renderer.previewState = previewState
            mtkView.delegate = renderer
            context.coordinator.renderer = renderer
        }

        let coordinator = context.coordinator
        mtkView.shouldInterceptDirectTouchForDrawing = { [weak coordinator] in
            coordinator?.shouldDirectTouchDraw() ?? false
        }
        mtkView.onPencilOrDrawBegan = { [weak coordinator] pt, isPencil in
            coordinator?.handleDrawBegan(screenPoint: pt, isPencil: isPencil)
        }
        mtkView.onPencilOrDrawMoved = { [weak coordinator] pt, isPencil in
            coordinator?.handleDrawMoved(screenPoint: pt, isPencil: isPencil)
        }
        mtkView.onPencilOrDrawEnded = { [weak coordinator] pt, isPencil in
            coordinator?.handleDrawEnded(screenPoint: pt, isPencil: isPencil)
        }
        mtkView.onPencilOrDrawCancelled = { [weak coordinator] in
            coordinator?.handleDrawCancelled()
        }

        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.delegate = coordinator
        mtkView.addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = coordinator
        mtkView.addGestureRecognizer(pinch)

        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleTap(_:)))
        mtkView.addGestureRecognizer(tap)

        return mtkView
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.parent = self
        if let renderer = context.coordinator.renderer {
            renderer.graph = graph
            renderer.camera = camera
            renderer.unitSystem = unitSystem
            renderer.showDimensions = showDimensions
            renderer.previewState = previewState
        }
        context.coordinator.refreshSpatialIndexIfNeeded()
    }

    @MainActor
    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: MetalViewportView
        var renderer: CADMetalRenderer?

        private var spatialIndex: CADSpatialIndex
        private var indexedGraphHash: Int = 0
        private var lastPanTranslation: CGPoint = .zero
        private var lastPinchScale: CGFloat = 1.0
        private var draggingVertexID: UUID?
        private var draggingVertexStartPos: Vec2?
        private var drawStartWorld: Vec2?

        init(parent: MetalViewportView) {
            self.parent = parent
            self.spatialIndex = CADSpatialIndex(graph: parent.graph)
            self.indexedGraphHash = parent.graph.hashValue
            super.init()
        }

        func refreshSpatialIndexIfNeeded() {
            let hash = parent.graph.hashValue
            if hash != indexedGraphHash {
                spatialIndex = CADSpatialIndex(graph: parent.graph)
                indexedGraphHash = hash
            }
        }

        func shouldDirectTouchDraw() -> Bool {
            if parent.pencilOnlyDrawing { return false }
            return parent.activeTool == .drawWall || parent.activeTool == .measure
        }

        // MARK: - Gestures (Finger Pan / Zoom / Tap)

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UIPanGestureRecognizer {
                // Allow 2-finger pan always; allow 1-finger pan unless finger-drawing is active.
                if gestureRecognizer.numberOfTouches >= 2 { return true }
                return !shouldDirectTouchDraw()
            }
            return true
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let location = gesture.location(in: view)
            let screenVec = Vec2(Double(location.x), Double(location.y))

            // Single-finger drag of a selected vertex moves that corner smoothly with snapping!
            if gesture.numberOfTouches == 1, parent.activeTool == .select {
                switch gesture.state {
                case .began:
                    refreshSpatialIndexIfNeeded()
                    let world = parent.camera.screenToWorld(screenVec)
                    let hitR = parent.camera.worldDistance(forScreenPoints: 22.0)
                    if case .vertex(let vid) = spatialIndex.hitTest(at: world, radius: hitR, in: parent.graph),
                       let v = parent.graph.vertices[vid], !v.isPinned {
                        draggingVertexID = vid
                        draggingVertexStartPos = v.position
                        parent.selectedVertexID = vid
                        return
                    }
                    lastPanTranslation = .zero

                case .changed:
                    if let vid = draggingVertexID {
                        let rawWorld = parent.camera.screenToWorld(screenVec)
                        var opts = parent.snapOptions
                        opts.snapRadius = parent.camera.worldDistance(forScreenPoints: 18.0)
                        let snap = SnapEngine.snap(
                            rawPoint: rawWorld,
                            in: parent.graph,
                            spatialIndex: spatialIndex,
                            options: opts,
                            ignoringVertexIDs: [vid]
                        )
                        parent.graph.moveVertex(vid, to: snap.point)
                        parent.loupeState = MagnifierLoupeState(
                            screenPoint: screenVec,
                            worldPoint: snap.point,
                            snapKind: snap.kind
                        )
                        updatePreview(start: nil, snap: snap)
                        return
                    }

                case .ended, .cancelled:
                    if let vid = draggingVertexID, let originalPos = draggingVertexStartPos,
                       let finalPos = parent.graph.vertices[vid]?.position {
                        // Restore original before executing command so Undo snapshot is exact.
                        parent.graph.moveVertex(vid, to: originalPos)
                        if originalPos.distance(to: finalPos) > 1e-4 {
                            parent.onCommitCommand(.moveVertex(vertexID: vid, from: originalPos, to: finalPos))
                        }
                        draggingVertexID = nil
                        draggingVertexStartPos = nil
                        parent.loupeState = nil
                        updatePreview(start: nil, snap: nil)
                        return
                    }
                default:
                    break
                }
            }

            // Camera pan.
            let translation = gesture.translation(in: view)
            switch gesture.state {
            case .began:
                lastPanTranslation = translation
            case .changed:
                let dx = Double(translation.x - lastPanTranslation.x)
                let dy = Double(translation.y - lastPanTranslation.y)
                lastPanTranslation = translation
                parent.camera.pan(byScreenDelta: Vec2(dx, dy))
                renderer?.camera = parent.camera
            default:
                lastPanTranslation = .zero
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            let focal = gesture.location(in: view)
            switch gesture.state {
            case .began:
                lastPinchScale = gesture.scale
            case .changed:
                let factor = Double(gesture.scale / max(lastPinchScale, 0.01))
                lastPinchScale = gesture.scale
                parent.camera.zoom(by: factor, aroundScreenPoint: Vec2(Double(focal.x), Double(focal.y)))
                renderer?.camera = parent.camera
            default:
                lastPinchScale = 1.0
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            let loc = gesture.location(in: view)
            let world = parent.camera.screenToWorld(Vec2(Double(loc.x), Double(loc.y)))
            refreshSpatialIndexIfNeeded()
            let hitR = parent.camera.worldDistance(forScreenPoints: 20.0)

            switch parent.activeTool {
            case .select:
                let hit = spatialIndex.hitTest(at: world, radius: hitR, in: parent.graph)
                parent.selectedVertexID = nil
                parent.selectedWallID = nil
                parent.selectedSymbolID = nil
                parent.selectedPhotoPinID = nil
                switch hit {
                case .vertex(let id): parent.selectedVertexID = id
                case .wall(let id): parent.selectedWallID = id
                case .symbol(let id): parent.selectedSymbolID = id
                case .photoPin(let id): parent.selectedPhotoPinID = id
                case nil: break
                }
                updatePreview(start: nil, snap: nil)

            case .door, .window:
                if case .wall(let wallID) = spatialIndex.hitTest(at: world, radius: hitR * 1.5, in: parent.graph),
                   let (a, b) = parent.graph.wallEndpoints(wallID) {
                    let proj = GeometryMath.project(point: world, ontoSegmentStart: a, end: b)
                    let offset = proj.t * a.distance(to: b)
                    let kind: Opening.Kind = (parent.activeTool == .door) ? .singleDoor : .window
                    parent.onPlaceOpening?(wallID, offset, kind)
                }

            case .symbol:
                parent.onPlaceSymbol?(world)

            case .photoPin:
                parent.onPlacePhotoPin?(world)

            case .drawWall, .measure:
                break
            }
        }

        // MARK: - Apple Pencil / Precision Drawing

        func handleDrawBegan(screenPoint: CGPoint, isPencil: Bool) {
            refreshSpatialIndexIfNeeded()
            let screenVec = Vec2(Double(screenPoint.x), Double(screenPoint.y))
            let rawWorld = parent.camera.screenToWorld(screenVec)
            var opts = parent.snapOptions
            opts.snapRadius = parent.camera.worldDistance(forScreenPoints: isPencil ? 14.0 : 20.0)

            let snap = SnapEngine.snap(rawPoint: rawWorld, in: parent.graph, spatialIndex: spatialIndex, options: opts)
            drawStartWorld = snap.point
            updatePreview(start: snap.point, snap: snap)
            parent.loupeState = MagnifierLoupeState(screenPoint: screenVec, worldPoint: snap.point, snapKind: snap.kind)
        }

        func handleDrawMoved(screenPoint: CGPoint, isPencil: Bool) {
            guard let start = drawStartWorld else { return }
            let screenVec = Vec2(Double(screenPoint.x), Double(screenPoint.y))
            let rawWorld = parent.camera.screenToWorld(screenVec)
            var opts = parent.snapOptions
            opts.snapRadius = parent.camera.worldDistance(forScreenPoints: isPencil ? 14.0 : 20.0)

            let snap = SnapEngine.snap(
                rawPoint: rawWorld,
                anchorPoint: start,
                in: parent.graph,
                spatialIndex: spatialIndex,
                options: opts
            )
            updatePreview(start: start, snap: snap)
            let lenText = parent.unitSystem.formatLength(start.distance(to: snap.point))
            parent.loupeState = MagnifierLoupeState(
                screenPoint: screenVec,
                worldPoint: snap.point,
                snapKind: snap.kind,
                lengthText: lenText
            )
        }

        func handleDrawEnded(screenPoint: CGPoint, isPencil: Bool) {
            defer {
                drawStartWorld = nil
                parent.loupeState = nil
                updatePreview(start: nil, snap: nil)
            }
            guard let start = drawStartWorld else { return }
            let screenVec = Vec2(Double(screenPoint.x), Double(screenPoint.y))
            let rawWorld = parent.camera.screenToWorld(screenVec)
            var opts = parent.snapOptions
            opts.snapRadius = parent.camera.worldDistance(forScreenPoints: isPencil ? 14.0 : 20.0)

            let snap = SnapEngine.snap(
                rawPoint: rawWorld,
                anchorPoint: start,
                in: parent.graph,
                spatialIndex: spatialIndex,
                options: opts
            )

            if parent.activeTool == .drawWall || isPencil {
                if start.distance(to: snap.point) >= 0.05 {
                    parent.onCommitCommand(
                        .addWall(
                            start: start,
                            end: snap.point,
                            thickness: parent.defaultWallThickness,
                            height: 2.65,
                            isLoadBearing: false,
                            layerID: Layer.defaultWallsID,
                            materialName: "Drywall"
                        )
                    )
                }
            }
        }

        func handleDrawCancelled() {
            drawStartWorld = nil
            parent.loupeState = nil
            updatePreview(start: nil, snap: nil)
        }

        private func updatePreview(start: Vec2?, snap: SnapResult?) {
            let newPreview = DrawingPreviewState(
                startPoint: start,
                currentSnap: snap,
                previewThickness: parent.defaultWallThickness,
                selectedWallID: parent.selectedWallID,
                selectedVertexID: parent.selectedVertexID,
                selectedSymbolID: parent.selectedSymbolID,
                selectedPhotoPinID: parent.selectedPhotoPinID
            )
            parent.previewState = newPreview
            renderer?.previewState = newPreview
        }
    }
}
#endif

import SwiftUI
import RealityKit
import CADCore
import CADExport

/// Interactive 3D architectural preview built in RealityKit from `Mesh3DExtruder` geometry,
/// supporting orbital rotation, pinch zoom, and direct `.usdz` export.
struct Preview3DView: View {
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RealityKitExtrudedView(graph: viewModel.document.graph)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Podgląd 3D")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if let usdzURL = viewModel.exportUSDZURL() {
                            ShareLink(item: usdzURL) {
                                Label("USDZ", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Zamknij") { dismiss() }
                    }
                }
        }
    }
}

private struct RealityKitExtrudedView: UIViewRepresentable {
    let graph: CADGraph

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        arView.environment.background = .color(.systemGroupedBackground)

        let extruded = Mesh3DExtruder.extrude(graph: graph)
        let rootAnchor = AnchorEntity(world: .zero)

        let modelPivot = Entity()
        modelPivot.position = -extruded.center3D

        if let floorEntity = makeModelEntity(
            from: extruded.floorMesh,
            color: UIColor(red: 0.78, green: 0.68, blue: 0.56, alpha: 1.0),
            roughness: 0.6
        ) {
            modelPivot.addChild(floorEntity)
        }

        if let wallEntity = makeModelEntity(
            from: extruded.wallMesh,
            color: UIColor(red: 0.94, green: 0.94, blue: 0.92, alpha: 1.0),
            roughness: 0.85
        ) {
            modelPivot.addChild(wallEntity)
        }

        let turntable = Entity()
        turntable.addChild(modelPivot)
        rootAnchor.addChild(turntable)

        // Directional studio lighting
        let keyLight = DirectionalLight()
        keyLight.light.intensity = 1800
        keyLight.look(at: .zero, from: SIMD3<Float>(6, 10, 6), relativeTo: nil)
        rootAnchor.addChild(keyLight)

        let fillLight = DirectionalLight()
        fillLight.light.intensity = 800
        fillLight.look(at: .zero, from: SIMD3<Float>(-6, 5, -6), relativeTo: nil)
        rootAnchor.addChild(fillLight)

        // Perspective orbital camera
        let cameraEntity = PerspectiveCamera()
        cameraEntity.position = SIMD3<Float>(0, 6.5, 9.0)
        cameraEntity.look(at: .zero, from: cameraEntity.position, relativeTo: nil)
        rootAnchor.addChild(cameraEntity)

        arView.scene.addAnchor(rootAnchor)

        context.coordinator.turntable = turntable
        context.coordinator.cameraEntity = cameraEntity

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        arView.addGestureRecognizer(pan)
        arView.addGestureRecognizer(pinch)

        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

    private func makeModelEntity(
        from submesh: ExtrudedSubmesh3D,
        color: UIColor,
        roughness: Float
    ) -> ModelEntity? {
        guard !submesh.positions.isEmpty, !submesh.indices.isEmpty else { return nil }
        var desc = MeshDescriptor(name: submesh.name)
        desc.positions = MeshBuffers.Positions(submesh.positions)
        desc.normals = MeshBuffers.Normals(submesh.normals)
        desc.primitives = .triangles(submesh.indices)

        guard let mesh = try? MeshResource.generate(from: [desc]) else { return nil }
        var mat = SimpleMaterial()
        mat.color = .init(tint: color)
        mat.roughness = .float(roughness)
        return ModelEntity(mesh: mesh, materials: [mat])
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var turntable: Entity?
        weak var cameraEntity: PerspectiveCamera?

        private var yaw: Float = 0
        private var pitch: Float = -0.35
        private var distance: Float = 11.0
        private var lastPan: CGPoint = .zero
        private var lastScale: CGFloat = 1.0

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pt = gesture.translation(in: view)
            switch gesture.state {
            case .began:
                lastPan = pt
            case .changed:
                let dx = Float(pt.x - lastPan.x)
                let dy = Float(pt.y - lastPan.y)
                lastPan = pt
                yaw += dx * 0.008
                pitch = max(-1.35, min(pitch + dy * 0.006, -0.08))
                updateOrbit()
            default:
                lastPan = .zero
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                lastScale = gesture.scale
            case .changed:
                let ratio = Float(lastScale / max(gesture.scale, 0.01))
                lastScale = gesture.scale
                distance = max(2.5, min(distance * ratio, 35.0))
                updateOrbit()
            default:
                lastScale = 1.0
            }
        }

        private func updateOrbit() {
            guard let cameraEntity else { return }
            let y = -sin(pitch) * distance
            let horiz = cos(pitch) * distance
            let x = sin(yaw) * horiz
            let z = cos(yaw) * horiz
            cameraEntity.position = SIMD3<Float>(x, y, z)
            cameraEntity.look(at: .zero, from: cameraEntity.position, relativeTo: nil)
        }
    }
}

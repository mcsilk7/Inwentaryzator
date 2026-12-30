#if canImport(Metal) && canImport(MetalKit) && canImport(UIKit) && os(iOS)
import Foundation
import Metal
import MetalKit
import simd
import CADCore

/// Uniform buffer matching `CameraUniforms` in `CADShaders.metal` (80 bytes, 16-byte aligned).
private struct CameraUniforms {
    var worldToNDC: simd_float3x3
    var viewportSize: SIMD2<Float>
    var cameraCenter: SIMD2<Float>
    var pointsPerMeter: Float
    var minorGridSpacing: Float
    var majorGridSpacing: Float
    var padding: Float = 0
}

/// High-performance 120 FPS Metal renderer for the 2D CAD viewport (`MTKViewDelegate`).
@MainActor
public final class CADMetalRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let gridPipeline: MTLRenderPipelineState
    private let fillPipeline: MTLRenderPipelineState
    private let linePipeline: MTLRenderPipelineState
    private let glyphPipeline: MTLRenderPipelineState
    private let fontAtlas: FontAtlas?
    private let samplerState: MTLSamplerState?

    // Reusable GPU buffers (grown only when capacity is exceeded to prevent per-frame heap churn).
    private var fillBuffer: MTLBuffer?
    private var fillVertexCount: Int = 0
    private var lineBuffer: MTLBuffer?
    private var lineVertexCount: Int = 0
    private var glyphBuffer: MTLBuffer?
    private var glyphVertexCount: Int = 0
    private var cachedLabels: [GPULabelItem] = []

    public var camera: Camera2D
    public var unitSystem: UnitSystem = .meters
    public var showDimensions: Bool = true
    public var graph: CADGraph = CADGraph() {
        didSet { isGeometryDirty = true }
    }
    public var previewState: DrawingPreviewState = DrawingPreviewState() {
        didSet { isGeometryDirty = true }
    }

    private var isGeometryDirty = true
    private var lastBatchPointsPerMeter: Double = -1

    public init?(mtkView: MTKView, initialCamera: Camera2D = Camera2D()) {
        guard let device = mtkView.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            return nil
        }

        self.device = device
        self.commandQueue = queue
        self.camera = initialCamera

        mtkView.device = device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.sampleCount = 4
        mtkView.preferredFramesPerSecond = 120
        mtkView.clearColor = MTLClearColor(red: 0.985, green: 0.988, blue: 0.994, alpha: 1.0)
        mtkView.isPaused = false
        mtkView.enableSetNeedsDisplay = false

        guard let library = Self.loadShaderLibrary(device: device) else {
            return nil
        }

        func makePipeline(vertex: String, fragment: String, blending: Bool) -> MTLRenderPipelineState? {
            guard let vFunc = library.makeFunction(name: vertex),
                  let fFunc = library.makeFunction(name: fragment) else {
                return nil
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vFunc
            desc.fragmentFunction = fFunc
            desc.rasterSampleCount = mtkView.sampleCount
            desc.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat
            if blending, let att = desc.colorAttachments[0] {
                att.isBlendingEnabled = true
                att.rgbBlendOperation = .add
                att.alphaBlendOperation = .add
                att.sourceRGBBlendFactor = .sourceAlpha
                att.destinationRGBBlendFactor = .oneMinusSourceAlpha
                att.sourceAlphaBlendFactor = .one
                att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: desc)
        }

        guard let gridP = makePipeline(vertex: "gridVertex", fragment: "gridFragment", blending: false),
              let fillP = makePipeline(vertex: "fillVertex", fragment: "fillFragment", blending: true),
              let lineP = makePipeline(vertex: "aaLineVertex", fragment: "aaLineFragment", blending: true),
              let glyphP = makePipeline(vertex: "glyphVertex", fragment: "glyphFragment", blending: true) else {
            return nil
        }

        self.gridPipeline = gridP
        self.fillPipeline = fillP
        self.linePipeline = lineP
        self.glyphPipeline = glyphP
        self.fontAtlas = FontAtlas(device: device, baseFontSizePoints: 24.0)

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        self.samplerState = device.makeSamplerState(descriptor: samplerDesc)

        super.init()
    }

    public func markDirty() {
        isGeometryDirty = true
    }

    // MARK: - MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let scale = max(view.contentScaleFactor, 1.0)
        camera.viewportSize = Vec2(Double(size.width / scale), Double(size.height / scale))
        isGeometryDirty = true
    }

    public func draw(in view: MTKView) {
        let boundsSize = view.bounds.size
        if boundsSize.width > 0 && boundsSize.height > 0 {
            let targetVP = Vec2(Double(boundsSize.width), Double(boundsSize.height))
            if targetVP.distanceSquared(to: camera.viewportSize) > 0.25 {
                camera.viewportSize = targetVP
                isGeometryDirty = true
            }
        }

        // Rebuild screen-dependent geometry (dimensions/snap glyph sizes) if zoom changed significantly.
        if lastBatchPointsPerMeter <= 0 || abs(camera.pointsPerMeter - lastBatchPointsPerMeter) / lastBatchPointsPerMeter > 0.08 {
            isGeometryDirty = true
        }

        if isGeometryDirty {
            rebuildGeometryBuffers()
            isGeometryDirty = false
            lastBatchPointsPerMeter = camera.pointsPerMeter
        }

        rebuildGlyphBuffer()

        guard let passDescriptor = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor) else {
            return
        }

        let (minorGrid, majorGrid) = adaptiveGridSpacings(pointsPerMeter: camera.pointsPerMeter)
        var uniforms = CameraUniforms(
            worldToNDC: camera.worldToNDCFloatMatrix,
            viewportSize: SIMD2<Float>(Float(camera.viewportSize.x), Float(camera.viewportSize.y)),
            cameraCenter: SIMD2<Float>(Float(camera.center.x), Float(camera.center.y)),
            pointsPerMeter: Float(camera.pointsPerMeter),
            minorGridSpacing: Float(minorGrid),
            majorGridSpacing: Float(majorGrid)
        )

        // Pass 1: Procedural infinite anti-aliased grid.
        encoder.setRenderPipelineState(gridPipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)

        // Pass 2: Triangulated room fills & mitered walls.
        if let fillBuffer, fillVertexCount > 0 {
            encoder.setRenderPipelineState(fillPipeline)
            encoder.setVertexBuffer(fillBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: fillVertexCount)
        }

        // Pass 3: Screen-space expanded anti-aliased lines (walls, doors, windows, symbols, dims, guides).
        if let lineBuffer, lineVertexCount > 0 {
            encoder.setRenderPipelineState(linePipeline)
            encoder.setVertexBuffer(lineBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: lineVertexCount)
        }

        // Pass 4: Font-atlas text labels (dimensions & room areas).
        if let atlas = fontAtlas, let sampler = samplerState, let glyphBuffer, glyphVertexCount > 0 {
            encoder.setRenderPipelineState(glyphPipeline)
            encoder.setVertexBuffer(glyphBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
            encoder.setFragmentTexture(atlas.texture, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: glyphVertexCount)
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Buffer Management

    private func rebuildGeometryBuffers() {
        let batch = MeshBuilder.build(
            graph: graph,
            camera: camera,
            unitSystem: unitSystem,
            preview: previewState,
            showDimensions: showDimensions
        )

        fillVertexCount = batch.fillVertices.count
        if fillVertexCount > 0 {
            upload(batch.fillVertices, into: &fillBuffer)
        }

        lineVertexCount = batch.lineVertices.count
        if lineVertexCount > 0 {
            upload(batch.lineVertices, into: &lineBuffer)
        }

        cachedLabels = batch.labels
    }

    private func rebuildGlyphBuffer() {
        guard let atlas = fontAtlas, !cachedLabels.isEmpty else {
            glyphVertexCount = 0
            return
        }

        var quads: [GPUGlyphVertex] = []
        quads.reserveCapacity(cachedLabels.count * 48)

        for label in cachedLabels {
            let screen = camera.worldToScreen(label.worldPosition)
            // Cull labels far outside viewport.
            if screen.x < -120 || screen.x > camera.viewportSize.x + 120 ||
               screen.y < -60 || screen.y > camera.viewportSize.y + 60 {
                continue
            }
            atlas.appendQuads(
                for: label,
                atScreenPos: SIMD2<Float>(Float(screen.x), Float(screen.y)),
                into: &quads
            )
        }

        glyphVertexCount = quads.count
        if glyphVertexCount > 0 {
            upload(quads, into: &glyphBuffer)
        }
    }

    private func upload<T>(_ array: [T], into buffer: inout MTLBuffer?) {
        let byteCount = array.count * MemoryLayout<T>.stride
        guard byteCount > 0 else { return }

        if buffer == nil || buffer!.length < byteCount {
            let allocSize = max(byteCount, (buffer?.length ?? 0) * 2)
            buffer = device.makeBuffer(length: allocSize, options: .storageModeShared)
        }
        guard let target = buffer else { return }
        array.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                target.contents().copyMemory(from: base, byteCount: byteCount)
            }
        }
    }

    private func adaptiveGridSpacings(pointsPerMeter: Double) -> (minor: Double, major: Double) {
        if pointsPerMeter >= 300 {
            return (0.05, 0.50)
        } else if pointsPerMeter >= 120 {
            return (0.10, 1.00)
        } else if pointsPerMeter >= 45 {
            return (0.25, 1.00)
        } else if pointsPerMeter >= 20 {
            return (0.50, 2.00)
        } else {
            return (1.00, 5.00)
        }
    }

    private static func loadShaderLibrary(device: MTLDevice) -> MTLLibrary? {
        if let lib = try? device.makeDefaultLibrary(bundle: Bundle.module) {
            return lib
        }
        if let lib = device.makeDefaultLibrary() {
            return lib
        }
        if let url = Bundle.module.url(forResource: "CADShaders", withExtension: "metal"),
           let source = try? String(contentsOf: url, encoding: .utf8),
           let lib = try? device.makeLibrary(source: source, options: nil) {
            return lib
        }
        return nil
    }
}
#endif

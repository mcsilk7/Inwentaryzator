#if canImport(ModelIO) && os(iOS)
import Foundation
import ModelIO
import CoreGraphics
import CADCore

/// Exports an extruded 3D floorplan with wall openings to Apple's `.usdz` format via `ModelIO`.
public enum USDZExporter {
    public enum ExportError: Error, LocalizedError {
        case emptyGeometry
        case failedToExport

        public var errorDescription: String? {
            switch self {
            case .emptyGeometry: return "The floorplan contains no walls or rooms to extrude."
            case .failedToExport: return "ModelIO failed to export the USDZ asset."
            }
        }
    }

    /// Extrudes `graph` to 3D and writes a `.usdz` file at `destinationURL`.
    public static func export(graph: CADGraph, to destinationURL: URL) throws {
        let extruded = Mesh3DExtruder.extrude(graph: graph)
        guard !extruded.wallMesh.indices.isEmpty || !extruded.floorMesh.indices.isEmpty else {
            throw ExportError.emptyGeometry
        }

        let allocator = MDLMeshBufferDataAllocator()
        let asset = MDLAsset(bufferAllocator: allocator)

        if !extruded.floorMesh.indices.isEmpty,
           let floorMDL = makeMDLMesh(
               from: extruded.floorMesh,
               allocator: allocator,
               baseColor: CGColor(red: 0.78, green: 0.68, blue: 0.56, alpha: 1.0),
               roughness: 0.65
           ) {
            asset.add(floorMDL)
        }

        if !extruded.wallMesh.indices.isEmpty,
           let wallMDL = makeMDLMesh(
               from: extruded.wallMesh,
               allocator: allocator,
               baseColor: CGColor(red: 0.92, green: 0.92, blue: 0.90, alpha: 1.0),
               roughness: 0.85
           ) {
            asset.add(wallMDL)
        }

        // ModelIO exports .usdz directly on iOS 17+ (fallback to .usda if extension differs).
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        try asset.export(to: destinationURL)
    }

    private static func makeMDLMesh(
        from submesh: ExtrudedSubmesh3D,
        allocator: MDLMeshBufferAllocator,
        baseColor: CGColor,
        roughness: Float
    ) -> MDLMesh? {
        guard !submesh.positions.isEmpty, !submesh.indices.isEmpty else { return nil }

        // Pack interleaved position (float3) + normal (float3) = 24 bytes per vertex.
        var packed = Data(capacity: submesh.positions.count * 24)
        for i in 0..<submesh.positions.count {
            let p = submesh.positions[i]
            let n = submesh.normals[i]
            var floats: [Float] = [p.x, p.y, p.z, n.x, n.y, n.z]
            packed.append(Data(bytes: &floats, count: 24))
        }

        let vertexBuffer = allocator.newBuffer(with: packed, type: .vertex)
        let indexData = submesh.indices.withUnsafeBytes { Data($0) }
        let indexBuffer = allocator.newBuffer(with: indexData, type: .index)

        let scattering = MDLPhysicallyPlausibleScatteringFunction()
        scattering.baseColor.color = baseColor
        scattering.roughness.floatValue = roughness
        let material = MDLMaterial(name: submesh.name, scatteringFunction: scattering)

        let mdlSubmesh = MDLSubmesh(
            name: submesh.name,
            indexBuffer: indexBuffer,
            indexCount: submesh.indices.count,
            indexType: .uInt32,
            geometryType: .triangles,
            material: material
        )

        let descriptor = MDLVertexDescriptor()
        descriptor.attributes[0] = MDLVertexAttribute(
            name: MDLVertexAttributePosition,
            format: .float3,
            offset: 0,
            bufferIndex: 0
        )
        descriptor.attributes[1] = MDLVertexAttribute(
            name: MDLVertexAttributeNormal,
            format: .float3,
            offset: 12,
            bufferIndex: 0
        )
        descriptor.layouts[0] = MDLVertexBufferLayout(stride: 24)

        return MDLMesh(
            vertexBuffer: vertexBuffer,
            vertexCount: submesh.positions.count,
            descriptor: descriptor,
            submeshes: [mdlSubmesh]
        )
    }
}
#endif

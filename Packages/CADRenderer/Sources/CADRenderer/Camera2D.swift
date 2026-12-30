import Foundation
import CADCore
#if canImport(simd)
import simd
#endif

/// Double-precision 2D CAD camera mapping world space (meters, +Y up) ↔ screen space (points, +Y down)
/// and Metal NDC (`[-1, 1]`, +Y up).
public struct Camera2D: Codable, Sendable, Hashable {
    /// World-space coordinate currently centered in the viewport (meters).
    public var center: Vec2
    /// Zoom factor in screen points per world meter.
    public var pointsPerMeter: Double
    /// Viewport size in screen points.
    public var viewportSize: Vec2

    public static let minPointsPerMeter: Double = 8.0
    public static let maxPointsPerMeter: Double = 2500.0

    public init(
        center: Vec2 = .zero,
        pointsPerMeter: Double = 80.0,
        viewportSize: Vec2 = Vec2(800, 600)
    ) {
        self.center = center
        self.pointsPerMeter = min(max(pointsPerMeter, Self.minPointsPerMeter), Self.maxPointsPerMeter)
        self.viewportSize = Vec2(max(viewportSize.x, 1.0), max(viewportSize.y, 1.0))
    }

    /// Converts a world-space point (meters, +Y up) to screen-space coordinates (points, +Y down).
    public func worldToScreen(_ world: Vec2) -> Vec2 {
        let sx = (world.x - center.x) * pointsPerMeter + viewportSize.x * 0.5
        let sy = -(world.y - center.y) * pointsPerMeter + viewportSize.y * 0.5
        return Vec2(sx, sy)
    }

    /// Converts a screen-space point (points, +Y down) to world-space coordinates (meters, +Y up).
    public func screenToWorld(_ screen: Vec2) -> Vec2 {
        let wx = (screen.x - viewportSize.x * 0.5) / pointsPerMeter + center.x
        let wy = -(screen.y - viewportSize.y * 0.5) / pointsPerMeter + center.y
        return Vec2(wx, wy)
    }

    /// Converts a world-space point to Metal Normalized Device Coordinates `[-1, 1]`.
    public func worldToNDC(_ world: Vec2) -> Vec2 {
        let ndcX = (world.x - center.x) * pointsPerMeter / (viewportSize.x * 0.5)
        let ndcY = (world.y - center.y) * pointsPerMeter / (viewportSize.y * 0.5)
        return Vec2(ndcX, ndcY)
    }

    /// Pans the camera by a screen-space delta (points, +Y down).
    public mutating func pan(byScreenDelta delta: Vec2) {
        center.x -= delta.x / pointsPerMeter
        center.y += delta.y / pointsPerMeter
    }

    /// Zooms the camera by `factor` while keeping the world point under `screenPoint` stationary.
    public mutating func zoom(by factor: Double, aroundScreenPoint screenPoint: Vec2) {
        guard factor > 0 else { return }
        let worldBefore = screenToWorld(screenPoint)
        pointsPerMeter = min(max(pointsPerMeter * factor, Self.minPointsPerMeter), Self.maxPointsPerMeter)
        let worldAfter = screenToWorld(screenPoint)
        center += (worldBefore - worldAfter)
    }

    /// Fits `worldBounds` comfortably into the current viewport with screen-point margin.
    public mutating func fit(worldBounds: Rect2D, paddingPoints: Double = 64.0) {
        let availW = max(viewportSize.x - paddingPoints * 2.0, 40.0)
        let availH = max(viewportSize.y - paddingPoints * 2.0, 40.0)
        let worldW = max(worldBounds.width, 0.5)
        let worldH = max(worldBounds.height, 0.5)

        center = worldBounds.center
        let targetScale = min(availW / worldW, availH / worldH)
        pointsPerMeter = min(max(targetScale, Self.minPointsPerMeter), Self.maxPointsPerMeter)
    }

    /// Currently visible world-space bounding box (for Quadtree culling).
    public var visibleWorldRect: Rect2D {
        let halfW = (viewportSize.x * 0.5) / pointsPerMeter
        let halfH = (viewportSize.y * 0.5) / pointsPerMeter
        return Rect2D(center: center, halfExtents: Vec2(halfW, halfH))
    }

    /// Converts a screen-point tolerance (e.g., 18 pt touch radius) into world meters.
    public func worldDistance(forScreenPoints points: Double) -> Double {
        points / pointsPerMeter
    }

    #if canImport(simd)
    /// Column-major `simd_double3x3` mapping homogeneous world `(x, y, 1)` → screen `(sx, sy, 1)`.
    public var worldToScreenMatrix: simd_double3x3 {
        let s = pointsPerMeter
        let tx = -center.x * s + viewportSize.x * 0.5
        let ty = center.y * s + viewportSize.y * 0.5
        return simd_double3x3(columns: (
            SIMD3<Double>(s, 0, 0),
            SIMD3<Double>(0, -s, 0),
            SIMD3<Double>(tx, ty, 1)
        ))
    }

    /// Inverse `simd_double3x3` mapping homogeneous screen `(sx, sy, 1)` → world `(x, y, 1)`.
    public var screenToWorldMatrix: simd_double3x3 {
        let invS = 1.0 / pointsPerMeter
        let tx = center.x - (viewportSize.x * 0.5) * invS
        let ty = center.y + (viewportSize.y * 0.5) * invS
        return simd_double3x3(columns: (
            SIMD3<Double>(invS, 0, 0),
            SIMD3<Double>(0, -invS, 0),
            SIMD3<Double>(tx, ty, 1)
        ))
    }

    /// Column-major `simd_float3x3` mapping homogeneous world `(x, y, 1)` → Metal NDC `[-1, 1]`.
    public var worldToNDCFloatMatrix: simd_float3x3 {
        let sx = Float(pointsPerMeter / (viewportSize.x * 0.5))
        let sy = Float(pointsPerMeter / (viewportSize.y * 0.5))
        let tx = Float(-center.x * pointsPerMeter / (viewportSize.x * 0.5))
        let ty = Float(-center.y * pointsPerMeter / (viewportSize.y * 0.5))
        return simd_float3x3(columns: (
            SIMD3<Float>(sx, 0, 0),
            SIMD3<Float>(0, sy, 0),
            SIMD3<Float>(tx, ty, 1)
        ))
    }
    #endif
}

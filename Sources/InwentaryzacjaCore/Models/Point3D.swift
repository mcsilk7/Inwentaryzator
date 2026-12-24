import Foundation

/// A 3D point or vector in meters in a right-handed Y-up coordinate system (matching ARKit / RoomPlan).
public struct Point3D: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var z: Double

    public static let zero = Point3D(x: 0, y: 0, z: 0)

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// Projects this 3D point onto the 2D floor plane (X-Z).
    /// Maps `(x, y, z) -> (x, -z)` to preserve right-handed 2D CAD orientation when viewing from +Y down.
    public func projectedToFloor2D() -> Point2D {
        Point2D(x: x, y: -z)
    }
}

/// A pure-Swift column-major 4x4 transformation matrix (Linux-compatible equivalent of `simd_float4x4`).
public struct Transform3D: Codable, Sendable, Hashable {
    /// Four columns, each storing 4 elements `[m0, m1, m2, m3]`.
    public var columns: [[Double]]

    public static let identity = Transform3D(
        columns: [
            [1, 0, 0, 0],
            [0, 1, 0, 0],
            [0, 0, 1, 0],
            [0, 0, 0, 1]
        ]
    )

    public init(columns: [[Double]]) {
        precondition(columns.count == 4 && columns.allSatisfy { $0.count == 4 }, "Transform3D requires a 4x4 matrix.")
        self.columns = columns
    }

    /// Creates a transform with translation `(x, y, z)` and rotation around the Y (vertical) axis in radians.
    public static func translationAndYaw(
        x: Double,
        y: Double = 0,
        z: Double,
        yawRadians: Double = 0
    ) -> Transform3D {
        let c = cos(yawRadians)
        let s = sin(yawRadians)
        return Transform3D(
            columns: [
                [c, 0, -s, 0],
                [0, 1, 0, 0],
                [s, 0, c, 0],
                [x, y, z, 1]
            ]
        )
    }

    /// Translation component extracted from the 4th column.
    public var translation: Point3D {
        Point3D(x: columns[3][0], y: columns[3][1], z: columns[3][2])
    }

    /// Transforms a 3D point by this 4x4 matrix (treating it as `(x, y, z, 1)`).
    public func transformPoint(_ p: Point3D) -> Point3D {
        let rx = columns[0][0] * p.x + columns[1][0] * p.y + columns[2][0] * p.z + columns[3][0]
        let ry = columns[0][1] * p.x + columns[1][1] * p.y + columns[2][1] * p.z + columns[3][1]
        let rz = columns[0][2] * p.x + columns[1][2] * p.y + columns[2][2] * p.z + columns[3][2]
        return Point3D(x: rx, y: ry, z: rz)
    }
}

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CADRenderer",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CADRenderer",
            targets: ["CADRenderer"]
        )
    ],
    dependencies: [
        .package(path: "../CADCore")
    ],
    targets: [
        .target(
            name: "CADRenderer",
            dependencies: [
                .product(name: "CADCore", package: "CADCore")
            ],
            resources: [
                .process("Shaders")
            ]
        ),
        .testTarget(
            name: "CADRendererTests",
            dependencies: ["CADRenderer", .product(name: "CADCore", package: "CADCore")]
        )
    ]
)

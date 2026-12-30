// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CADExport",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CADExport",
            targets: ["CADExport"]
        )
    ],
    dependencies: [
        .package(path: "../CADCore")
    ],
    targets: [
        .target(
            name: "CADExport",
            dependencies: [
                .product(name: "CADCore", package: "CADCore")
            ]
        ),
        .testTarget(
            name: "CADExportTests",
            dependencies: ["CADExport", .product(name: "CADCore", package: "CADCore")]
        )
    ]
)

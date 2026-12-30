// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "CADScanner",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CADScanner",
            targets: ["CADScanner"]
        )
    ],
    dependencies: [
        .package(path: "../CADCore")
    ],
    targets: [
        .target(
            name: "CADScanner",
            dependencies: [
                .product(name: "CADCore", package: "CADCore")
            ]
        ),
        .testTarget(
            name: "CADScannerTests",
            dependencies: ["CADScanner", .product(name: "CADCore", package: "CADCore")]
        )
    ]
)

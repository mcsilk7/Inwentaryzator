// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Inwentaryzator",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "InwentaryzacjaCore",
            targets: ["InwentaryzacjaCore"]
        ),
        .library(
            name: "InwentaryzacjaIOS",
            targets: ["InwentaryzacjaIOS"]
        ),
        .executable(
            name: "inwentaryzator-cli",
            targets: ["InwentaryzatorCLI"]
        )
    ],
    targets: [
        .target(
            name: "InwentaryzacjaCore"
        ),
        .target(
            name: "InwentaryzacjaIOS",
            dependencies: ["InwentaryzacjaCore"]
        ),
        .executableTarget(
            name: "InwentaryzatorCLI",
            dependencies: ["InwentaryzacjaCore"]
        ),
        .testTarget(
            name: "InwentaryzacjaCoreTests",
            dependencies: ["InwentaryzacjaCore"]
        )
    ]
)

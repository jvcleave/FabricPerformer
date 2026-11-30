// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "PerformerCore",
    platforms: [
        .macOS("15.0"),
    ],
    products: [
        .library(
            name: "PerformerCore",
            targets: ["PerformerCore"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/jvcleave/MocapData.git", revision: "023ec9153e365ba6d6aeaa5b8d4ea0a14f51c798"),
    ],
    targets: [
        .target(
            name: "PerformerCore",
            dependencies: [.product(name: "MocapData", package: "MocapData")]
        ),
        .testTarget(
            name: "PerformerCoreTests",
            dependencies: ["PerformerCore"]
        ),
    ]
)

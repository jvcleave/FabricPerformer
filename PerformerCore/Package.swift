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
        .package(url: "https://github.com/jvcleave/MocapData.git", revision: "dc4577d7afdcfc1f800713882b08bf40f7707e42"),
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

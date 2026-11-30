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
        .package(url: "https://github.com/jvcleave/MocapData.git", revision: "01de7a57b78f18eb4a9bd8c57ef5d9ea3e2fd5f0"),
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

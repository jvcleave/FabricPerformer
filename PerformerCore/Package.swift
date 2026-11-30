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
        .package(url: "https://github.com/jvcleave/CMCaptureKit.git", revision: "6de4c09ecbabb04bcded04e670a24d9edcaf76d9"),
    ],
    targets: [
        .target(
            name: "PerformerCore",
            dependencies: [.product(name: "CMData", package: "CMCaptureKit")]
        ),
        .testTarget(
            name: "PerformerCoreTests",
            dependencies: ["PerformerCore"]
        ),
    ]
)

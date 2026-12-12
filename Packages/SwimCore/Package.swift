// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "SwimCore",
    platforms: [
        .iOS(.v18),
        .watchOS(.v11),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "SwimCore",
            targets: ["SwimCore"]
        ),
    ],
    targets: [
        .target(
            name: "SwimCore"
        ),
        .testTarget(
            name: "SwimCoreTests",
            dependencies: ["SwimCore"]
        ),
    ]
)

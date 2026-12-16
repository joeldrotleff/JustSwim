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
        .library(
            name: "SwimHealthKit",
            targets: ["SwimHealthKit"]
        ),
    ],
    targets: [
        .target(
            name: "SwimCore"
        ),
        .target(
            name: "SwimHealthKit",
            dependencies: ["SwimCore"]
        ),
        .target(
            name: "ObjCExceptionCatcher",
            path: "Tests/ObjCExceptionCatcher"
        ),
        .testTarget(
            name: "SwimCoreTests",
            dependencies: ["SwimCore"],
            resources: [.copy("Recordings")]
        ),
        .testTarget(
            name: "SwimHealthKitTests",
            dependencies: ["SwimHealthKit", "ObjCExceptionCatcher"]
        ),
    ]
)

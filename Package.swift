// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Isle",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "IsleCore", targets: ["IsleCore"]),
        .library(name: "IsleIsland", targets: ["IsleIsland"]),
        .executable(name: "Isle", targets: ["IsleApp"])
    ],
    targets: [
        .systemLibrary(
            name: "CIsleCore",
            path: "Sources/CIsleCore"
        ),
        .target(
            name: "IsleCore",
            dependencies: ["CIsleCore"],
            path: "Sources/IsleCore"
        ),
        .target(
            name: "IsleIsland",
            dependencies: ["IsleCore"],
            path: "Sources/IsleIsland"
        ),
        .executableTarget(
            name: "IsleApp",
            dependencies: ["IsleCore", "IsleIsland"],
            path: "Sources/IsleApp"
        ),
        .testTarget(
            name: "IsleCoreTests",
            dependencies: ["IsleCore"],
            path: "Tests/IsleCoreTests"
        ),
        .testTarget(
            name: "IsleIslandTests",
            dependencies: ["IsleIsland"],
            path: "Tests/IsleIslandTests"
        )
    ]
)

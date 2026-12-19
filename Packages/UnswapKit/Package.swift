// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "UnswapKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "UnswapCore", targets: ["UnswapCore"]),
        .library(name: "UnswapSystem", targets: ["UnswapSystem"]),
        .executable(name: "unswap-cli", targets: ["unswap-cli"])
    ],
    targets: [
        .target(name: "UnswapCore"),
        .target(name: "UnswapSystem", dependencies: ["UnswapCore"]),
        .executableTarget(name: "unswap-cli", dependencies: ["UnswapCore", "UnswapSystem"]),
        .testTarget(
            name: "UnswapCoreTests",
            dependencies: ["UnswapCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "UnswapSystemTests", dependencies: ["UnswapSystem"], exclude: ["Captures"]),
        .testTarget(name: "UnswapCLITests", dependencies: ["unswap-cli"])
    ]
)

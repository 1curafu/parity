// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Parity",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "ParityCore",
            targets: ["ParityCore"]
        ),
        .executable(
            name: "parity",
            targets: ["ParityCLI"]
        )
    ],
    targets: [
        .target(
            name: "ParityCore",
            path: "Sources/ParityCore"
        ),
        .executableTarget(
            name: "ParityCLI",
            dependencies: ["ParityCore"],
            path: "Sources/ParityCLI"
        ),
        .testTarget(
            name: "ParityCoreTests",
            dependencies: ["ParityCore"],
            path: "Tests/ParityCoreTests"
        )
    ]
)

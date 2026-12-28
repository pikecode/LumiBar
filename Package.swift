// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LumiBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "LumiBarCore",
            targets: ["LumiBarCore"]
        ),
        .executable(
            name: "LumiBar",
            targets: ["LumiBar"]
        )
    ],
    targets: [
        .target(
            name: "LumiBarCore",
            path: "Sources/LumiBarCore"
        ),
        .executableTarget(
            name: "LumiBar",
            dependencies: ["LumiBarCore"],
            path: "Sources/LumiBar"
        ),
        .executableTarget(
            name: "LumiBarSelfTest",
            dependencies: ["LumiBarCore"],
            path: "Tests/LumiBarTests"
        ),
        .testTarget(
            name: "LumiBarAppTests",
            dependencies: ["LumiBarCore", "LumiBar"],
            path: "Tests/LumiBarAppTests"
        )
    ]
)

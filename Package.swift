// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Kanbug",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "KanbugCore", targets: ["KanbugCore"]),
        .executable(name: "kanbug", targets: ["KanbugCLI"]),
        .executable(name: "KanbugApp", targets: ["KanbugApp"])
    ],
    targets: [
        .target(
            name: "CNotify",
            path: "Sources/CNotify",
            publicHeadersPath: "include"
        ),
        .target(
            name: "KanbugCore",
            dependencies: ["CNotify"],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "KanbugCLI",
            dependencies: ["KanbugCore"]
        ),
        .executableTarget(
            name: "KanbugApp",
            dependencies: ["KanbugCore"]
        ),
        .testTarget(
            name: "KanbugCoreTests",
            dependencies: ["KanbugCore"]
        )
    ]
)

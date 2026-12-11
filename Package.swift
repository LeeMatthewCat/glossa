// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReadingApp",
    platforms: [
        .macOS(.v15),
        .iOS(.v16)
    ],
    products: [
        .library(
            name: "ReadingCore",
            targets: ["ReadingCore"]
        ),
        .executable(
            name: "ReadingApp",
            targets: ["ReadingApp"]
        )
    ],
    targets: [
        .target(
            name: "ReadingCore",
            path: "Sources/ReadingCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "ReadingApp",
            dependencies: ["ReadingCore"],
            path: "Sources/ReadingApp",
            resources: [
                .copy("Resources/WebRenderer")
            ]
        ),
        .target(
            name: "ReadingTestSupport",
            path: "Tests/ReadingTestSupport"
        ),
        .testTarget(
            name: "ReadingCoreTests",
            dependencies: ["ReadingCore", "ReadingTestSupport"],
            path: "Tests/ReadingCoreTests"
        ),
        .testTarget(
            name: "ReadingAppTests",
            dependencies: ["ReadingApp", "ReadingCore", "ReadingTestSupport"],
            path: "Tests/ReadingAppTests"
        )
    ]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EjektrCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "EjektrCore", targets: ["EjektrCore"])],
    targets: [
        .target(name: "CProc"),
        .target(name: "EjektrCore", dependencies: ["CProc"]),
        // Test helper: holds files open in various ways. Not part of the app.
        .executableTarget(name: "EjektrFixture", dependencies: ["EjektrCore"]),
        .testTarget(name: "EjektrCoreTests", dependencies: ["EjektrCore"]),
        .testTarget(name: "EjektrIntegrationTests", dependencies: ["EjektrCore", "EjektrFixture"]),
    ]
)

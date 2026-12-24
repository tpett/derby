// swift-tools-version: 6.0
import PackageDescription

// Throwaway spike M0.5a. Never imported by the app.
let package = Package(
    name: "m0-5a-projector",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "ProjectorCore"),
        .executableTarget(
            name: "projector-spike",
            dependencies: ["ProjectorCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "ProjectorCoreTests", dependencies: ["ProjectorCore"]),
    ]
)

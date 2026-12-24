// swift-tools-version: 6.0
import PackageDescription

// Throwaway spike M0.4a. Never imported by the app.
let package = Package(
    name: "m0-4a-camera",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CameraHarnessCore"),
        .executableTarget(
            name: "camera-harness",
            dependencies: ["CameraHarnessCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "CameraHarnessCoreTests", dependencies: ["CameraHarnessCore"]),
    ]
)

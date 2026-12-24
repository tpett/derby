// swift-tools-version:6.0
import PackageDescription

// Throwaway spike (M0.2). Never imported by the app.
let package = Package(
    name: "PrintSpike",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PrintSpike",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)

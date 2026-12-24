// swift-tools-version: 6.0
import PackageDescription

// Throwaway spike M0.3a. Never imported by the app.
let package = Package(
    name: "m0-3a-serial",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/armadsen/ORSSerialPort.git", from: "2.1.0")
    ],
    targets: [
        .executableTarget(
            name: "serial-spike",
            dependencies: [.product(name: "ORSSerial", package: "ORSSerialPort")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)

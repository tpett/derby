// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "wdth",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "wdth", path: "Sources/wdth")]
)

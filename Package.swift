// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Derby",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DerbyCore", targets: ["DerbyCore"]),
        .library(name: "DerbyStore", targets: ["DerbyStore"]),
        .library(name: "DerbyTimer", targets: ["DerbyTimer"]),
        .library(name: "DerbyEngine", targets: ["DerbyEngine"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1"),
    ],
    targets: [
        .target(name: "DerbyCore"),
        .target(
            name: "DerbyStore",
            dependencies: [
                "DerbyCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]
        ),
        .target(name: "DerbyTimer"),
        .target(
            name: "DerbyEngine",
            dependencies: ["DerbyCore", "DerbyStore", "DerbyTimer"]
        ),
        .executableTarget(
            name: "DerbyRehearsal",
            dependencies: ["DerbyEngine", "DerbyStore"]
        ),
        .executableTarget(
            name: "DerbyAuditWriter",
            dependencies: ["DerbyStore"],
            path: "Tests/DerbyAuditWriter"
        ),
        .testTarget(name: "DerbyCoreTests", dependencies: ["DerbyCore"]),
        .testTarget(
            name: "DerbyStoreTests", dependencies: ["DerbyStore", "DerbyAuditWriter"]),
        .testTarget(name: "DerbyTimerTests", dependencies: ["DerbyTimer"], exclude: ["Fixtures"]),
        .testTarget(name: "DerbyEngineTests", dependencies: ["DerbyEngine"]),
    ],
    swiftLanguageModes: [.v6]
)

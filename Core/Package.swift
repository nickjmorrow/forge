// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ForgeCore",
    platforms: [.macOS(.v15), .iOS(.v18), .watchOS(.v11)],
    products: [
        .library(name: "ForgeCore", targets: ["ForgeCore"]),
        // What the home-screen widget reads, Foundation only, so the widget needn't link the database.
        .library(name: "ForgeWidgetData", targets: ["ForgeWidgetData"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
        .package(url: "https://github.com/nickjmorrow/shared-ui", from: "0.11.0"),
    ],
    targets: [
        .target(name: "ForgeCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift"), .product(name: "SharedLog", package: "shared-ui")]),
        .target(name: "ForgeWidgetData"),
        .testTarget(name: "ForgeCoreTests", dependencies: ["ForgeCore", "ForgeWidgetData", .product(name: "GRDB", package: "GRDB.swift")]),
    ]
)

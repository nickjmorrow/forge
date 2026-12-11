// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ForgeUI",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "ForgeUI", targets: ["ForgeUI"]),
        // The Routines widget's view and its check-off intent, without the database, for the widget extension.
        .library(name: "ForgeWidgetUI", targets: ["ForgeWidgetUI"]),
    ],
    dependencies: [.package(path: "../Core"), .package(url: "https://github.com/nickjmorrow/shared-ui", from: "0.12.0")],
    targets: [
        .target(name: "ForgeUI", dependencies: [.product(name: "ForgeCore", package: "Core"), .product(name: "ForgeWidgetData", package: "Core"),
                                                .product(name: "SharedUI", package: "shared-ui")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "ForgeWidgetUI", dependencies: [.product(name: "ForgeWidgetData", package: "Core"), .product(name: "SharedUI", package: "shared-ui")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "ForgeUITests", dependencies: ["ForgeUI", "ForgeWidgetUI", .product(name: "ForgeCore", package: "Core"), .product(name: "ForgeWidgetData", package: "Core")],
                    swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)

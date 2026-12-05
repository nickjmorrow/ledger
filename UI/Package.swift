// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LedgerUI",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "LedgerUI", targets: ["LedgerUI"])],
    dependencies: [.package(path: "../Core"), .package(url: "https://github.com/nickjmorrow/shared-ui", from: "0.5.18")],
    targets: [
        .target(name: "LedgerUI", dependencies: [.product(name: "LedgerCore", package: "Core"), .product(name: "SharedUI", package: "shared-ui")],
                swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "LedgerUITests", dependencies: ["LedgerUI", .product(name: "LedgerCore", package: "Core")],
                    swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)

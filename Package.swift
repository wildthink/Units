// swift-tools-version:6.1

import PackageDescription

let package = Package(
    name: "Units",
    products: [
        .library(
            name: "Units",
            targets: ["Units"]
        ),
        .executable(
            name: "unit",
            targets: ["CLI"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
    ],
    targets: [
        .target(
            name: "Units",
            dependencies: []
        ),
        .executableTarget(
            name: "CLI",
            dependencies: [
                "Units",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(
            name: "UnitsTests",
            dependencies: ["Units"]
        ),
        .testTarget(
            name: "PerformanceTests",
            dependencies: ["Units"]
        ),
    ],
    swiftLanguageModes: [.v5, .version("6")]
)

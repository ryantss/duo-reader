// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "DuoReaderCore",
    products: [
        .library(name: "DuoReaderCore", targets: ["DuoReaderCore"])
    ],
    targets: [
        .target(name: "DuoReaderCore"),
        .testTarget(
            name: "DuoReaderCoreTests",
            dependencies: ["DuoReaderCore"]
        )
    ]
)

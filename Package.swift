// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PaperBook",
    platforms: [
        .macOS(.v26),
    ],
    products: [
        .executable(
            name: "PaperBook",
            targets: ["PaperBookApp"],
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/groue/GRDB.swift.git",
            exact: "7.11.1",
        ),
    ],
    targets: [
        .target(
            name: "PaperBook",
        ),
        .target(
            name: "PaperBookPersistence",
            dependencies: [
                "PaperBook",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
        ),
        .executableTarget(
            name: "PaperBookApp",
            dependencies: [
                "PaperBook",
                "PaperBookPersistence",
            ],
        ),
        .testTarget(
            name: "PaperBookTests",
            dependencies: ["PaperBook"],
        ),
        .testTarget(
            name: "PaperBookPersistenceTests",
            dependencies: [
                "PaperBook",
                "PaperBookPersistence",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
        ),
    ],
)

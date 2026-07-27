// swift-tools-version: 6.2

import PackageDescription

let cameraUsageInfoPlist = "\(Context.packageDirectory)/Sources/PaperBookApp/Info.plist"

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
        .target(
            name: "PaperBookCamera",
            dependencies: ["PaperBook"],
        ),
        .target(
            name: "PaperBookVision",
            dependencies: ["PaperBook"],
        ),
        .executableTarget(
            name: "PaperBookApp",
            dependencies: [
                "PaperBook",
                "PaperBookCamera",
                "PaperBookPersistence",
                "PaperBookVision",
            ],
            exclude: ["Info.plist"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker",
                    "-sectcreate",
                    "-Xlinker",
                    "__TEXT",
                    "-Xlinker",
                    "__info_plist",
                    "-Xlinker",
                    cameraUsageInfoPlist,
                ]),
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
        .testTarget(
            name: "PaperBookCameraTests",
            dependencies: [
                "PaperBook",
                "PaperBookCamera",
            ],
        ),
        .testTarget(
            name: "PaperBookVisionTests",
            dependencies: [
                "PaperBook",
                "PaperBookVision",
            ],
        ),
        .testTarget(
            name: "PaperBookIntegrationTests",
            dependencies: [
                "PaperBook",
                "PaperBookCamera",
                "PaperBookPersistence",
                "PaperBookVision",
            ],
        ),
    ],
)

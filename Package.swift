// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Fensterbank",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AswasCore", targets: ["AswasCore"]),
        .library(name: "FensterbankShared", targets: ["FensterbankShared"]),
        .executable(name: "Fensterbank", targets: ["AswasApp"]),
        .executable(name: "AswasFinderPoC", targets: ["AswasFinderPoC"])
    ],
    targets: [
        .target(
            name: "AswasCore",
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "AswasFinderPoCCore"
        ),
        // Shared with the Finder extension, which Scripts/build-app.sh compiles with
        // swiftc because SwiftPM cannot build an .appex.
        .target(
            name: "FensterbankShared"
        ),
        .executableTarget(
            name: "AswasApp",
            dependencies: ["AswasCore", "FensterbankShared"]
        ),
        .executableTarget(
            name: "AswasFinderPoC",
            dependencies: ["AswasCore", "AswasFinderPoCCore"],
            resources: [
                .process("Resources")
            ]
        ),
        .testTarget(
            name: "AswasFinderPoCCoreTests",
            dependencies: ["AswasFinderPoCCore"]
        ),
        .testTarget(
            name: "FensterbankSharedTests",
            dependencies: ["FensterbankShared"]
        ),
        .testTarget(
            name: "AswasCoreTests",
            dependencies: ["AswasCore"]
        )
    ]
)

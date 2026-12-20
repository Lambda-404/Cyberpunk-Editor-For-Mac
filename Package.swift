// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CyberpunkEditorForMac",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "CyberSaveCore",
            targets: ["CyberSaveCore"]
        ),
        .executable(
            name: "CyberpunkEditorForMac",
            targets: ["CyberpunkEditorForMac"]
        )
    ],
    targets: [
        .target(
            name: "CyberSaveCore",
            dependencies: [],
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "CyberpunkEditorForMac",
            dependencies: ["CyberSaveCore"]
        ),
        .testTarget(
            name: "CyberSaveCoreTests",
            dependencies: ["CyberSaveCore"]
        )
    ]
)

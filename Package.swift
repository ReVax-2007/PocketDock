// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PocketDock",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PocketDock",
            path: "Sources/PocketDock",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Copied into every generated folder bundle; forwards the Dock click to PocketDock.
        .executableTarget(
            name: "FolderLauncher",
            path: "Sources/FolderLauncher",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "PocketDockTests",
            dependencies: ["PocketDock"],
            path: "Tests/PocketDockTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)

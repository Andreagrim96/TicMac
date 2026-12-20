// swift-tools-version: 5.9

// For editing in Xcode / VS Code and quick `swift build` checks only.
// The distributable app, screen saver bundle and DMG are produced by scripts/build.sh.

import PackageDescription

let package = Package(
    name: "TicMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TicMac", targets: ["TicMac"]),
        .library(name: "TicMacSaver", type: .dynamic, targets: ["TicMacSaver"]),
    ],
    targets: [
        .target(name: "TicMacCore", path: "Sources/Core"),
        .executableTarget(name: "TicMac", dependencies: ["TicMacCore"], path: "Sources/App"),
        .target(name: "TicMacSaver", dependencies: ["TicMacCore"], path: "Sources/Saver"),
    ],
    swiftLanguageVersions: [.v5]
)

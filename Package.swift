// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SimDeck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SimDeck", targets: ["SimDeck"]),
        .library(name: "SimDeckCore", targets: ["SimDeckCore"]),
        // Lowercase, so it can't clash with the SimDeck app binary on case-insensitive disks.
        .executable(name: "simdeckctl", targets: ["SimDeckCtl"]),
    ],
    targets: [
        // Platform-neutral engine: finds tools, runs simctl/adb, parses output.
        // Foundation only, so it builds and tests on Linux too.
        .target(name: "SimDeckCore"),
        // The macOS menu bar app (SwiftUI).
        .executableTarget(
            name: "SimDeck",
            dependencies: ["SimDeckCore"],
            resources: [.copy("Resources/SimDeckLabels.dex")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // The command line tool: argument parsing and commands (Foundation only, builds on Linux).
        .target(name: "SimDeckCommandLine", dependencies: ["SimDeckCore"]),
        // `simdeckctl`, a thin main around SimDeckCommandLine.
        .executableTarget(name: "SimDeckCtl", dependencies: ["SimDeckCommandLine"]),
        .testTarget(name: "SimDeckCoreTests", dependencies: ["SimDeckCore"]),
        .testTarget(name: "SimDeckCommandLineTests", dependencies: ["SimDeckCommandLine", "SimDeckCore"]),
        // Renders the app's panel to PNGs on a Mac (only when SIMDECK_RENDER_DIR is set).
        .testTarget(
            name: "SimDeckAppTests",
            dependencies: ["SimDeck", "SimDeckCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)

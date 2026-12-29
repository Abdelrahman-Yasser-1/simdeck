// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SimDeck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SimDeck", targets: ["SimDeck"]),
        .library(name: "SimDeckCore", targets: ["SimDeckCore"]),
    ],
    targets: [
        // Platform-neutral engine: finds tools, runs simctl/adb, parses output.
        // Foundation only, so it builds and tests on Linux too.
        .target(name: "SimDeckCore"),
        // The macOS menu bar app (SwiftUI).
        .executableTarget(
            name: "SimDeck",
            dependencies: ["SimDeckCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "SimDeckCoreTests", dependencies: ["SimDeckCore"]),
    ]
)

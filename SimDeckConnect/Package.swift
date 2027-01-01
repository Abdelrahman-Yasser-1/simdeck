// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SimDeckConnect",
    platforms: [.iOS(.v15)],
    products: [.library(name: "SimDeckConnect", targets: ["SimDeckConnect"])],
    targets: [
        .target(
            name: "SimDeckConnect",
            cSettings: [.define("SIMDECK_DEBUG", .when(configuration: .debug))],
            linkerSettings: [.linkedFramework("Network", .when(configuration: .debug))]
        )
    ]
)

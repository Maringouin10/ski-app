// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SkiCore",
    platforms: [.iOS(.v17), .macOS(.v14), .watchOS(.v10)],
    products: [
        .library(name: "SkiCore", targets: ["SkiCore"])
    ],
    targets: [
        .target(name: "SkiCore", resources: [.process("Resources")]),
        .testTarget(name: "SkiCoreTests", dependencies: ["SkiCore"])
    ]
)

// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HarmoniQ",
    platforms: [
        .iOS(.v16), .macOS(.v13), .tvOS(.v16), .watchOS(.v9), .visionOS(.v1)
    ],
    products: [
        .library(name: "HarmoniQ", targets: ["HarmoniQ"])
    ],
    targets: [
        .target(name: "HarmoniQ"),
        .testTarget(name: "HarmoniQTests", dependencies: ["HarmoniQ"])
    ]
)

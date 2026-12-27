// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SessionLog",
    targets: [
        .target(name: "SessionLog"),
        .testTarget(name: "SessionLogTests", dependencies: ["SessionLog"])
    ]
)

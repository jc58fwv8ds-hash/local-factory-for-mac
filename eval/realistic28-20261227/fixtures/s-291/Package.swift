// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StreamingPlayback",
    targets: [
        .target(name: "StreamingPlayback"),
        .testTarget(name: "StreamingPlaybackTests", dependencies: ["StreamingPlayback"])
    ]
)

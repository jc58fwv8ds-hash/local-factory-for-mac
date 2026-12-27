// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CappedCounter",
    targets: [
        .target(name: "CappedCounter"),
        .testTarget(name: "CappedCounterTests", dependencies: ["CappedCounter"])
    ]
)

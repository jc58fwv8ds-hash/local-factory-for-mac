// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ProfileMerger",
    targets: [
        .target(name: "ProfileMerger"),
        .testTarget(name: "ProfileMergerTests", dependencies: ["ProfileMerger"])
    ]
)

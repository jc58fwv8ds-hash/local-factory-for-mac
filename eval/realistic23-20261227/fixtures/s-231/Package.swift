// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SlidingCache",
    targets: [
        .target(name: "SlidingCache"),
        .testTarget(name: "SlidingCacheTests", dependencies: ["SlidingCache"])
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RegionResolver",
    targets: [
        .target(name: "RegionResolver"),
        .testTarget(name: "RegionResolverTests", dependencies: ["RegionResolver"])
    ]
)

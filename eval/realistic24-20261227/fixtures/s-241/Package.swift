// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TagMatcher",
    targets: [
        .target(name: "TagMatcher"),
        .testTarget(name: "TagMatcherTests", dependencies: ["TagMatcher"])
    ]
)

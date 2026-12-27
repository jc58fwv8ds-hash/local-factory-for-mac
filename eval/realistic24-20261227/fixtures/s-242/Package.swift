// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Deduplicator",
    targets: [
        .target(name: "Deduplicator"),
        .testTarget(name: "DeduplicatorTests", dependencies: ["Deduplicator"])
    ]
)

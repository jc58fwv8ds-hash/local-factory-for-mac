// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SyncCache",
    targets: [
        .target(name: "SyncCache"),
        .testTarget(name: "SyncCacheTests", dependencies: ["SyncCache"])
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ConfigPipeline",
    targets: [
        .target(name: "ConfigPipeline"),
        .testTarget(name: "ConfigPipelineTests", dependencies: ["ConfigPipeline"])
    ]
)

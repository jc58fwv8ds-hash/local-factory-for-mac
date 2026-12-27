// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaskBoard",
    targets: [
        .target(name: "TaskBoard"),
        .testTarget(name: "TaskBoardTests", dependencies: ["TaskBoard"])
    ]
)

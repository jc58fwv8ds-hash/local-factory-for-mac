// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HelpDeskQueue",
    targets: [
        .target(name: "HelpDeskQueue"),
        .testTarget(name: "HelpDeskQueueTests", dependencies: ["HelpDeskQueue"])
    ]
)

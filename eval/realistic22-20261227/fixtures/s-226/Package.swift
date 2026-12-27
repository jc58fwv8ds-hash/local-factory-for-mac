// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TicketQueue",
    targets: [
        .target(name: "TicketQueue"),
        .testTarget(name: "TicketQueueTests", dependencies: ["TicketQueue"])
    ]
)

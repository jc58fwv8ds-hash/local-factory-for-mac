// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Leaderboard",
    targets: [
        .target(name: "Leaderboard"),
        .testTarget(name: "LeaderboardTests", dependencies: ["Leaderboard"])
    ]
)

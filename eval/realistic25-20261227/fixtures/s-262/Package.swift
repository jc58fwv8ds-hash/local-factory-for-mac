// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PriceRounder",
    targets: [
        .target(name: "PriceRounder"),
        .testTarget(name: "PriceRounderTests", dependencies: ["PriceRounder"])
    ]
)

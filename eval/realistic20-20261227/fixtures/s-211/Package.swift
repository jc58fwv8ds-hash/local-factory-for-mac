// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LibraryLending",
    targets: [
        .target(name: "LibraryLending"),
        .testTarget(name: "LibraryLendingTests", dependencies: ["LibraryLending"])
    ]
)

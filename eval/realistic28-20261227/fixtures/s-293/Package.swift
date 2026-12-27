// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InsuranceClaim",
    targets: [
        .target(name: "InsuranceClaim"),
        .testTarget(name: "InsuranceClaimTests", dependencies: ["InsuranceClaim"])
    ]
)

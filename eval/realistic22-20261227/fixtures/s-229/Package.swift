// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CouponBook",
    targets: [
        .target(name: "CouponBook"),
        .testTarget(name: "CouponBookTests", dependencies: ["CouponBook"])
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShipmentTracking",
    targets: [
        .target(name: "ShipmentTracking"),
        .testTarget(name: "ShipmentTrackingTests", dependencies: ["ShipmentTracking"])
    ]
)

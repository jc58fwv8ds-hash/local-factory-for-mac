// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InventoryReserver",
    targets: [
        .target(name: "InventoryReserver"),
        .testTarget(name: "InventoryReserverTests", dependencies: ["InventoryReserver"])
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WarehouseShift",
    targets: [
        .target(name: "WarehouseShift"),
        .testTarget(name: "WarehouseShiftTests", dependencies: ["WarehouseShift"])
    ]
)

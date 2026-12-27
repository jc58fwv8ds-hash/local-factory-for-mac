// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ParkingGarage",
    targets: [
        .target(name: "ParkingGarage"),
        .testTarget(name: "ParkingGarageTests", dependencies: ["ParkingGarage"])
    ]
)

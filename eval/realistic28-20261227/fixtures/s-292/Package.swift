// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RestaurantReservation",
    targets: [
        .target(name: "RestaurantReservation"),
        .testTarget(name: "RestaurantReservationTests", dependencies: ["RestaurantReservation"])
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PermissionSet",
    targets: [
        .target(name: "PermissionSet"),
        .testTarget(name: "PermissionSetTests", dependencies: ["PermissionSet"])
    ]
)

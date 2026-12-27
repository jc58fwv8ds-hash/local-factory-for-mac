// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PasswordStrength",
    targets: [
        .target(name: "PasswordStrength"),
        .testTarget(name: "PasswordStrengthTests", dependencies: ["PasswordStrength"])
    ]
)

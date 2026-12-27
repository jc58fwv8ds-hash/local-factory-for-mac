// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LoanApproval",
    targets: [
        .target(name: "LoanApproval"),
        .testTarget(name: "LoanApprovalTests", dependencies: ["LoanApproval"])
    ]
)

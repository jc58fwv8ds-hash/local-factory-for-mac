// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrialNotes",
    targets: [
        .target(name: "TrialNotes"),
        .testTarget(name: "TrialNotesTests", dependencies: ["TrialNotes"])
    ]
)

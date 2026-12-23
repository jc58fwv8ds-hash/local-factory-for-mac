import Foundation

/// An iPhone project on disk with these Swift files, gone when it is no longer held.
final class CodeFolder {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarnessCode-\(UUID())")

    init(_ files: [String: String], project: String = "IPHONEOS_DEPLOYMENT_TARGET = 18.0;") throws {
        for (path, text) in files.merging(["App.xcodeproj/project.pbxproj": project], uniquingKeysWith: { mine, _ in mine }) {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
    }

    deinit { try? FileManager.default.removeItem(at: root) }
}

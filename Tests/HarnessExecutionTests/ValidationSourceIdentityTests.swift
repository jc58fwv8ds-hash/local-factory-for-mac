import Foundation
@testable import HarnessExecution
import Testing

struct ValidationSourceIdentityTests {
    @Test func buildArtifactDirectoriesAreExcludedFromTheSizeLimit() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ValidationSourceIdentity-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("let value = 1".utf8).write(to: root.appendingPathComponent("Example.swift"))

        // A build output directory with a file well over the per-file and total limits must not count against
        // the validation-source budget at all.
        let outputs = root.appendingPathComponent("outputs")
        try FileManager.default.createDirectory(at: outputs, withIntermediateDirectories: true)
        try Data(count: 40 * 1_048_576).write(to: outputs.appendingPathComponent("App.app.zip"))

        let buildCache = root.appendingPathComponent(".build")
        try FileManager.default.createDirectory(at: buildCache, withIntermediateDirectories: true)
        try Data(count: 10 * 1_048_576).write(to: buildCache.appendingPathComponent("artifact.o"))

        let digest = try await ValidationSourceIdentity.digest(root: root)
        #expect(!digest.isEmpty)
    }

    @Test func oversizedSourceReportsTheLargestOffendersInTheErrorMessage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ValidationSourceIdentity-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("let value = 1".utf8).write(to: root.appendingPathComponent("Example.swift"))
        // Source itself (not a build directory) carrying a file past the single-file cap.
        try Data(count: 20 * 1_048_576).write(to: root.appendingPathComponent("Huge.bin"))

        do {
            _ = try await ValidationSourceIdentity.digest(root: root)
            Issue.record("Expected sourceTooLarge")
        } catch let RecordedValidationError.sourceTooLarge(detail) {
            #expect(detail.contains("Huge.bin"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}

import Foundation
@testable import HarnessCore
import Testing

/// A crash that ended the tests is repaired where the project caused it, not in whatever was saved last.
struct CrashPlaceTests {
    private static let missing = #"SwiftData/DataUtilities.swift:85: Fatal error: Couldn't find \Plant.next on Plant with fields "#
        + #"[SwiftData.Schema.PropertyMetadata(name: "id", keypath: \Plant.id, defaultValue: nil, metadata: nil), "#
        + #"SwiftData.Schema.PropertyMetadata(name: "name", keypath: \Plant.name, defaultValue: nil, metadata: nil)]"#

    private func project(_ files: [String: String], _ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("crash-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        for (path, text) in files {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        try body(root)
    }

    private func analysis(_ output: String, _ root: URL) -> BuildFailureAnalysis? {
        BuildFailureAnalyzer.analyze(report: .init(startedAt: .now, finishedAt: .now, checks: [ProjectValidationCheck(
            kind: .xcodeTest, succeeded: false, exitCode: 65, output: output, outputWasTruncated: false, duration: 0)]), rootPath: root.path)
    }

    @Test func aCrashInsideAFrameworkGoesToTheQueryThatNamesTheProperty() throws {
        try project([
            "App/Plant.swift": "@Model final class Plant {\n    var name = \"\"\n    var next: Date { .now }\n}",
            "App/A.swift": "let order = KeyPathComparator(\\Plant.next)",
            "App/ListView.swift": "struct ListView: View {\n    @Query(sort: \\Plant.next) private var plants: [Plant]\n}",
            "AppTests/PlantTests.swift": "let key = SortDescriptor(\\Plant.next)",
        ]) { root in
            // The build before the tests compiled a file: that is no failure of the file.
            let output = """
            SwiftCompile normal arm64 Compiling\\ PlantTests.swift \(root.path)/AppTests/PlantTests.swift (in target 'AppTests' from project 'App')
            \(Self.missing)
            2026-12-24 00:56:35.269634+0900 App[17991:17009527] \(Self.missing)
            \tApp (17991) encountered an error (The test runner crashed before establishing connection: App)
            ** TEST FAILED **
            """
            let found = try #require(analysis(output, root))
            #expect(found.diagnostics.map(\.relativePath) == ["App/ListView.swift"])
            #expect(found.diagnostics.first?.line == 2)
            #expect(found.diagnostics.first?.message.hasSuffix("with fields id, name") == true)
            let instruction = try #require(found.repairInstruction)
            #expect(instruction.contains("@Query からその項目を外して") && !instruction.contains("PropertyMetadata"))
        }
    }

    @Test func aCrashInAFileOfTheProjectGoesToItsLine() throws {
        try project(["App/Reader.swift": "let first = [Int]()[0]", "App/DataUtilities.swift": "enum DataUtilities {}"]) { root in
            let own = "App/Reader.swift:1: Fatal error: Unexpectedly found nil while unwrapping an Optional value"
            #expect(CrashPlace.diagnostics(output: own, rootURL: root, kind: .xcodeTest).map { [$0.relativePath, "\($0.line ?? 0)"] }
                == [["App/Reader.swift", "1"]])
            // The framework's file has the name of one of the project's.
            #expect(CrashPlace.diagnostics(output: Self.missing, rootURL: root, kind: .xcodeTest).isEmpty)
            // Nothing in the message says where: the project is not blamed at random.
            let nowhere = "Swift/ContiguousArrayBuffer.swift:600: Fatal error: Index out of range"
            #expect(analysis(nowhere, root)?.diagnostics.isEmpty == true)
        }
    }

    @Test func aBuildErrorComesBeforeACrash() throws {
        try project(["App/A.swift": "let a = b", "App/ListView.swift": "@Query(sort: \\.next) private var plants: [Plant]"]) { root in
            let error = "\(root.path)/App/A.swift:1:9: error: cannot find 'b' in scope\n"
            #expect(analysis(error + Self.missing, root)?.diagnostics.map(\.relativePath) == ["App/A.swift"])
            // The type may be left out of the key path.
            #expect(analysis(Self.missing, root)?.diagnostics.map(\.relativePath) == ["App/ListView.swift"])
        }
    }
}

import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// 2026-11-26 baseline (mojisu, an empty project): every multi-file plan stopped with 「作成先フォルダが存在しません」 for
/// Sources/line-stats, Sources/LineCounter and Tests, although Tests existed and Sources/line-stats was made by hand.
struct ArtifactPlanFolderTests {
    private func plan(_ paths: [String], existing: [String]) throws -> ArtifactCreationPlan {
        let files = paths.map { #"{"path":"\#($0)","instruction":"作る"}"# }.joined(separator: ",")
        return try ArtifactPlanResponseParser.plan(from: #"{"files":["# + files + "]}", instruction: "x", existingPaths: existing)
    }

    @Test func anEmptyProjectsPlanMayPutFilesInNewFolders() throws {
        let made = try plan(["Package.swift", "Sources/line-stats/main.swift", "Tests/LineStatsTests/LineStatsTests.swift"], existing: [])
        #expect(made.targets.count == 3)
        #expect(try plan(["Sources/LineCounter/Counter.swift", "Tests/CounterTests.swift"], existing: ["Package.swift"]).targets.count == 2)
    }

    /// 2026-12-24: a plan named every file under 「…Suri4」; the app 「…Suru4」 was built without them and called done.
    @Test func aFolderSpeltNearlyRightIsTheOneThatIsThere() throws {
        let app = "ShokubutsuMizuyariKanriSuru4", wrong = "ShokubutsuMizuyariKanriSuri4"
        let existing = ["\(app)/ContentView.swift", "\(app)/Models/Plant.swift", "\(app)Tests/PlantTests.swift"]
        #expect(try plan(["\(wrong)/Models/Plant.swift", "\(wrong)/Views/NoteSheet.swift", "\(wrong)Tests/NoteTests.swift", "\(wrong)/ContentView.swift"],
                         existing: existing).targets.map(\.relativePath)
            == ["\(app)/Models/Plant.swift", "\(app)/Views/NoteSheet.swift", "\(app)Tests/NoteTests.swift", "\(app)/ContentView.swift"])
        // The same file under both spellings is one step.
        #expect(try plan(["\(app)/ContentView.swift", "\(wrong)/ContentView.swift"], existing: existing).targets.count == 1)
    }

    @Test func aFolderThatIsMeantToBeNewStaysAsItIsWritten() throws {
        let existing = ["Sources/FeatureListA/A.swift", "Sources/Application2/B.swift", "Sources/Views/C.swift", "Sources/PlantStoreView/D.swift",
                        "Sources/PlantStoreVies/E.swift"]
        for path in ["Sources/FeatureListB/A.swift", "Sources/Application3/B.swift", "Sources/View/C.swift", "Sources/PlantStoreVieu/D.swift",
                     "Sources/Settings/F.swift", "sources/Views/G.swift", "H.swift"] {
            #expect(try plan([path], existing: existing).targets.map(\.relativePath) == [path])
        }
    }

    /// A project that Xcode keeps in step with its folders, one that names its files, and a Swift package.
    @Test func filesTheAppIsBuiltWithoutAreFound() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("uncompiled-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ path: String, _ text: String = "import SwiftUI\n") throws {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let saved = ["App/Models/Plant.swift", "Apq/Models/Note.swift", "Kit/Sources/Kit/Kit.swift", "Old/Named.swift", "Apq/readme.md"]
        for path in saved { try write(path) }
        try write("Kit/Package.swift")
        #expect(UncompiledFileCheck.diagnostics(rootURL: root, savedFiles: saved).isEmpty)   // no Xcode project
        try write("App.xcodeproj/project.pbxproj", """
        D1 /* App */ = {
            isa = PBXFileSystemSynchronizedRootGroup;
            exceptions = (J1 /* Exceptions */);
            path = App;
            sourceTree = "<group>";
        };
        F1 /* Named.swift */ = {isa = PBXFileReference; path = Named.swift; sourceTree = "<group>"; };
        """)
        #expect(UncompiledFileCheck.diagnostics(rootURL: root, savedFiles: saved + ["Apq/Gone.swift"]).map(\.asRemaining)
            == ["Note.swift（Xcode のどのターゲットにも入っていないフォルダにあるので、アプリには入っていません）"])
        try write("project.yml")
        #expect(UncompiledFileCheck.diagnostics(rootURL: root, savedFiles: saved).isEmpty)
    }

    @Test func newFoldersStayBoundedAndVisible() {
        let available: Set<String> = [".", "sources"]
        #expect(ArtifactPlanDirectoryPolicy.allowsParent("Sources", availableDirectories: available))
        #expect(ArtifactPlanDirectoryPolicy.allowsParent("Sources/App/Views/Rows", availableDirectories: available))
        #expect(!ArtifactPlanDirectoryPolicy.allowsParent("A/B/C/D", availableDirectories: available))
        #expect(!ArtifactPlanDirectoryPolicy.allowsParent("Sources/.secret", availableDirectories: available))
        #expect(!ArtifactPlanDirectoryPolicy.allowsParent(".build/x", availableDirectories: available))
        #expect(!ArtifactPlanDirectoryPolicy.allowsParent("Sources/build", availableDirectories: available))
        #expect(throws: ArtifactPlanInferenceError.self) { try plan(["A/B/C/D/E.swift", "Sources/B.swift"], existing: []) }
    }

    @Test func theSaveSideMakesTheFoldersItWasAllowed() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("plan-folders-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Tests"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let editor = ProjectFileEditor()
        // An existing empty folder and new folders under the root.
        try await editor.validateCreationPath(rootPath: root.path, relativePath: "Tests/MojisuTests.swift")
        try await editor.validateCreationPath(rootPath: root.path, relativePath: "Sources/line-stats/main.swift")
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path))  // checking makes nothing
        await #expect(throws: ProjectFileEditError.self) {
            try await editor.validateCreationPath(rootPath: root.path, relativePath: "A/B/C/D/E.swift")
        }
        await #expect(throws: ProjectFileEditError.self) {
            try await editor.validateCreationPath(rootPath: root.path, relativePath: "Sources/.hidden/main.swift")
        }
        let proposal = try await editor.makeCreationProposal(rootPath: root.path, relativePath: "Sources/line-stats/main.swift",
                                                             proposedContent: "print(1)\n")
        try await editor.apply(rootPath: root.path, proposal: proposal)
        let written = root.appendingPathComponent("Sources/line-stats/main.swift")
        #expect(try String(contentsOf: written, encoding: .utf8) == "print(1)\n")
    }
}

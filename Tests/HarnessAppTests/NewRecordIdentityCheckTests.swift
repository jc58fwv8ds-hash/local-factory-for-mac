import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24 (eval/real-use-20261223): 「植物ごとにメモを書けるようにして」。`store.add(...)` made the second plant;
/// `store.updateNote(plant: store.plants.first!, note: note)` wrote its note to the first one instead.
@Suite struct NewRecordIdentityCheckTests {
    private static let sheet = """
    import SwiftUI
    struct AddPlantSheet: View {
        @State private var name = "", note = ""
        var body: some View {
            Button("追加") {
                store.add(name: name, interval: 7)
                store.updateNote(plant: store.plants.first!, note: note)
            }
        }
    }
    """

    private func project(_ setting: String, _ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("new-record-identity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        for (path, text) in files.merging(["App.xcodeproj/project.pbxproj": setting], uniquingKeysWith: { $1 }) {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        return root
    }

    @Test func theIncidentItselfIsFound() {
        let findings = NewRecordIdentityCheck.findings(in: "App/AddPlantSheet.swift", Self.sheet)
        #expect(findings == [.init(path: "App/AddPlantSheet.swift", line: 6, made: "add", aimed: "updateNote")])
        #expect(findings.first?.message.contains("`add`") == true && findings.first?.message.contains("`updateNote`") == true)
    }

    @Test func theReturnedReferenceUsedDirectlyIsLeftAlone() {
        let fixed = Self.sheet.replacingOccurrences(of: "store.add(name: name, interval: 7)", with: "let made = store.add(name: name, interval: 7)")
            .replacingOccurrences(of: "store.plants.first!", with: "made")
        #expect(!fixed.contains("first!"))
        #expect(NewRecordIdentityCheck.findings(in: "App/AddPlantSheet.swift", fixed).isEmpty)
    }

    @Test func aDifferentReceiverOrAFirstThatIsNotAfterAnAddIsLeftAlone() {
        #expect(NewRecordIdentityCheck.findings(in: "App/X.swift", """
        Button("追加") {
            store.add(name: name, interval: 7)
            other.updateNote(plant: other.plants.first!, note: note)
        }
        """).isEmpty)
        #expect(NewRecordIdentityCheck.findings(in: "App/X.swift", """
        Button("見る") {
            store.updateNote(plant: store.plants.first!, note: note)
        }
        """).isEmpty)
    }

    // MARK: - Whether a project's own tests already try two

    private static let app = ["App/AddPlantSheet.swift": sheet, "App/Plant.swift": "import SwiftData\n@Model final class Plant {}"]

    @Test func noCoveringTestMeansTheFindingStands() throws {
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app)
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in nil })
        #expect(diagnostics.map(\.relativePath) == ["App/AddPlantSheet.swift"])
    }

    @Test func aTestThatMakesAndAimsAtTwoClearsTheFinding() throws {
        let covering = """
        import Testing
        @testable import App
        struct PlantStoreTests {
            @Test func eachNoteStaysWithItsOwnPlant() {
                let store = Store()
                store.add(name: "バラ", interval: 3)
                store.updateNote(plant: store.plants[0], note: "バラのメモ")
                store.add(name: "ユリ", interval: 5)
                store.updateNote(plant: store.plants[1], note: "ユリのメモ")
                #expect(store.plants[0].note == "バラのメモ")
                #expect(store.plants[1].note == "ユリのメモ")
            }
        }
        """
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app.merging(["AppTests/PlantStoreTests.swift": covering]) { $1 })
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in nil })
        #expect(diagnostics.isEmpty)
    }

    @Test func aTestThatOnlyEverMakesOneDoesNotClearIt() throws {
        let single = """
        import Testing
        @testable import App
        struct PlantStoreTests {
            @Test func aNoteCanBeWritten() {
                let store = Store()
                store.add(name: "バラ", interval: 3)
                store.updateNote(plant: store.plants[0], note: "メモ")
                #expect(store.plants[0].note == "メモ")
            }
        }
        """
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app.merging(["AppTests/PlantStoreTests.swift": single]) { $1 })
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in nil })
        #expect(diagnostics.map(\.relativePath) == ["App/AddPlantSheet.swift"])
    }

    /// 2026-12-25 mutation audit: `made` ("add") twice is not enough by itself — two plants with the *same* note, or a
    /// second plant never aimed at at all, never actually tries telling two apart.
    @Test func aTestThatMakesTwoButAimsAtOnlyOneDoesNotClearIt() throws {
        let onlyOneAimedAt = """
        import Testing
        @testable import App
        struct PlantStoreTests {
            @Test func secondPlantIsNeverGivenItsOwnNote() {
                let store = Store()
                store.add(name: "バラ", interval: 3)
                store.updateNote(plant: store.plants[0], note: "メモ")
                store.add(name: "ユリ", interval: 5)
                #expect(store.plants.count == 2)
                #expect(store.plants[0].note == "メモ")
            }
        }
        """
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app.merging(["AppTests/PlantStoreTests.swift": onlyOneAimedAt]) { $1 })
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in nil })
        #expect(diagnostics.map(\.relativePath) == ["App/AddPlantSheet.swift"])
    }

    /// 2026-12-25 mutation audit: calling the aim twice on the one plant it ever made (changing one note twice) also
    /// matches `aims.count >= 2` without `made` also happening twice — but that never puts two different plants side by
    /// side either, so it must not clear the finding.
    @Test func aimingTwiceAtTheOnlyOneEverMadeDoesNotClearIt() throws {
        let onlyOneMade = """
        import Testing
        @testable import App
        struct PlantStoreTests {
            @Test func aNoteCanBeChanged() {
                let store = Store()
                store.add(name: "バラ", interval: 3)
                store.updateNote(plant: store.plants[0], note: "最初のメモ")
                store.updateNote(plant: store.plants[0], note: "直したメモ")
                #expect(store.plants[0].note == "直したメモ")
                #expect(store.plants.count == 1)
            }
        }
        """
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app.merging(["AppTests/PlantStoreTests.swift": onlyOneMade]) { $1 })
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in nil })
        #expect(diagnostics.map(\.relativePath) == ["App/AddPlantSheet.swift"])
    }

    @Test func aTestWithNoAssertionsDoesNotClearIt() throws {
        let noAssertions = """
        import Testing
        @testable import App
        struct PlantStoreTests {
            @Test func addingDoesNotCrash() {
                let store = Store()
                store.add(name: "バラ", interval: 3)
                store.updateNote(plant: store.plants[0], note: "バラのメモ")
                store.add(name: "ユリ", interval: 5)
                store.updateNote(plant: store.plants[1], note: "ユリのメモ")
            }
        }
        """
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app.merging(["AppTests/PlantStoreTests.swift": noAssertions]) { $1 })
        defer { try? FileManager.default.removeItem(at: root) }
        let diagnostics = NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in nil })
        #expect(diagnostics.map(\.relativePath) == ["App/AddPlantSheet.swift"])
    }

    @Test func onlyWhatThisRunWroteIsReported() throws {
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", Self.app)
        defer { try? FileManager.default.removeItem(at: root) }
        // Already there before this run, unchanged: not news.
        #expect(NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: ["App/AddPlantSheet.swift"], before: { _ in Self.sheet }).isEmpty)
        // Not part of what this run saved at all.
        #expect(NewRecordIdentityCheck.diagnostics(rootURL: root, savedFiles: [], before: { _ in nil }).isEmpty)
    }
}

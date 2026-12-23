import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24, three runs: the sheet handed the memo (then the place) to `store.add`, which did not take it; the repairs went to the
/// sheet and dropped it, and the run said 「できました」 with a field that saved nothing.
@Suite struct ExtraArgumentRetargetTests {
    private static let store = """
    import SwiftData

    @Observable final class Store {
        // func add(name: String) was here
        func add(name: String, interval: Int) { insert(name) }
        func water(plant: Plant) {}
    }
    """
    private static let sheet = """
    struct AddPlantSheet: View {
        @Environment(\\.store) private var store
        @State private var note = ""
        var body: some View {
            Button("追加") {
                store.add(name: name.trimmingCharacters(in: .whitespaces),
                          interval: Int(interval), note: note)
            }
        }
    }
    """
    private static let list = """
    struct ContentView: View {
        var body: some View {
            List {}.sheet(item: $chosen) { plant in
                AddPlantSheet(plant: plant)
            }
        }
    }
    """

    private func retargeted(_ files: [String: String], _ errors: [(String, Int, Int, String)]) throws -> [BuildFailureDiagnostic] {
        let folder = try CodeFolder(files)
        return ExtraArgumentRetarget.retarget(errors.map {
            BuildFailureDiagnostic(validationKind: .build, relativePath: $0.0, line: $0.1, column: $0.2, message: $0.3)
        }, rootURL: folder.root)
    }
    private let app = ["App/Store.swift": store, "App/AddPlantSheet.swift": sheet, "App/ContentView.swift": list]

    /// The error stands at the value, which may be on another line than the function's name.
    @Test func aValueTheFunctionDoesNotTakeIsBroughtToTheFunction() throws {
        let found = try #require(retargeted(app, [("App/AddPlantSheet.swift", 7, 53, "extra argument 'note' in call")]).first)
        #expect(found.relativePath == "App/Store.swift")
        #expect(found.line == 5)
        #expect(found.message.contains("AddPlantSheet.swift の 7 行目"))
        #expect(found.message.contains("`add` はまだ `note` を受け取りません"))
        #expect(found.message.contains("interval: Int(interval), note: note)"))
    }

    @Test func aScreenThatTakesNothingIsBroughtToTheScreen() throws {
        let found = try #require(retargeted(app, [("App/ContentView.swift", 4, 33, "argument passed to call that takes no arguments")]).first)
        #expect(found.relativePath == "App/AddPlantSheet.swift")
        #expect(found.message.contains("`AddPlantSheet(plant: plant)`"))
    }

    /// Advice for these errors is to fit the call to the function and leave the function as it is; it goes by their English words.
    @Test func theMessageDrawsNoAdviceAgainstIt() throws {
        let found = try retargeted(app, [("App/AddPlantSheet.swift", 7, 53, "extra argument 'note' in call")])
        #expect(!found[0].message.contains("argument"))
    }

    /// Two callers with the same new value are one change to the function.
    @Test func theSameChangeIsToldOnce() throws {
        var files = app
        files["App/Edit.swift"] = Self.sheet.replacingOccurrences(of: "AddPlantSheet", with: "Edit")
        let error = "extra argument 'note' in call"
        #expect(try retargeted(files, [("App/AddPlantSheet.swift", 7, 53, error), ("App/Edit.swift", 7, 53, error)]).map(\.relativePath) == ["App/Store.swift"])
    }

    @Test func severalValuesByTheirPlaces() throws {
        var files = app
        files["App/AddPlantSheet.swift"] = Self.sheet.replacingOccurrences(of: "note: note)", with: "note: note, place: self.place)")
        let found = try retargeted(files, [("App/AddPlantSheet.swift", 6, 22, "extra arguments at positions #3, #4 in call")])
        #expect(found[0].relativePath == "App/Store.swift")
        #expect(found[0].message.contains("`note`と`place`"))
    }

    /// What the caller made up, or got wrong in another way too, is the caller's to put right (2026-12-13, 2026-12-23).
    @Test(arguments: [
        ("store.add(name: name, lastWatered: Date())", 43, "extra argument 'lastWatered' in call"),
        ("store.add(name: name, isNew: true)", 37, "extra argument 'isNew' in call"),
        ("store.add(name: name, kind: .indoor)", 36, "extra argument 'kind' in call"),
        ("store.add(name: name, title: \"新しい植物\")", 37, "extra argument 'title' in call"),
        ("AddPlantSheet(isPresented: $isPresented)", 35, "argument passed to call that takes no arguments"),
        ("Schema([Plant.self], metadata: version)", 40, "extra argument 'metadata' in call"),
        ("add(name: name, plant)", 24, "extra arguments at positions #1, #2 in call"),
    ])
    func whatTheCallerMadeUpStaysWithTheCaller(call: String, column: Int, message: String) throws {
        let screen = "struct Screen: View {\n    var body: some View {\n        \(call)\n    }\n}"
        let found = try retargeted(["App/Store.swift": Self.store, "App/AddPlantSheet.swift": Self.sheet, "App/Screen.swift": screen],
                                   [("App/Screen.swift", 3, column, message)])
        #expect(found.map(\.relativePath) == ["App/Screen.swift"])
        #expect(found.map(\.message) == [message])
    }

    /// Another error on the same line, two functions of that name, or a test that calls it.
    @Test func whereItIsNotSureTheErrorStaysWhereItIs() throws {
        let error = ("App/AddPlantSheet.swift", 7, 53, "extra argument 'note' in call")
        #expect(try retargeted(app, [error, ("App/AddPlantSheet.swift", 7, 20, "missing argument for parameter 'every' in call")]).map(\.relativePath)
            == ["App/AddPlantSheet.swift", "App/AddPlantSheet.swift"])
        var two = app
        two["App/Other.swift"] = "final class Shelf { func add(name: String) {} }"
        #expect(try retargeted(two, [error]).map(\.relativePath) == ["App/AddPlantSheet.swift"])
        var tests = app
        tests["AppTests/StoreTests.swift"] = Self.sheet
        #expect(try retargeted(tests, [("AppTests/StoreTests.swift", 7, 53, "extra argument 'note' in call")]).map(\.relativePath) == ["AppTests/StoreTests.swift"])
    }

    /// From the compiler's output to the file that is repaired.
    @Test func theRepairOfAFailedBuildGoesToTheFunction() throws {
        let folder = try CodeFolder(app)
        let check = ProjectValidationCheck(kind: .xcodeBuild, succeeded: false, exitCode: 65,
                                           output: folder.root.path + "/App/AddPlantSheet.swift:7:53: error: extra argument 'note' in call",
                                           outputWasTruncated: false, duration: 1)
        let plan = BuildFailureAnalyzer.analyze(report: .init(startedAt: .now, finishedAt: .now, checks: [check]), rootPath: folder.root.path)?.repairPlan
        #expect(plan?.targets.map(\.relativePath) == ["App/Store.swift"])
    }
}

import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24: 「植物ごとにメモを書けるようにして」 was reported as done with a screen for the memo of a plant that nothing opened.
@Suite struct UnopenedScreenCheckTests {
    private static let list = """
    struct ContentView: View {
        @Query private var plants: [Plant]
        @State private var isAdding = false
        var body: some View {
            NavigationStack {
                List { ForEach(plants) { plant in PlantRow(plant: plant) } }
                    .navigationTitle("植物")
                    .sheet(isPresented: $isAdding) { AddSheet() }
            }
        }
    }
    """
    private static let row = "struct PlantRow: View {\n    let plant: Plant\n    var body: some View { Text(plant.name) }\n}"
    private static let edit = """
    struct EditSheet: View {
        @Environment(\\.dismiss) private var dismiss
        @Bindable var plant: Plant
        @Binding var isOpen: Bool
        let onSave: (Plant) -> Void
        var title = "編集"
        @State private var note: String = ""
        var isShort: Bool { let limit: Int
            limit = 3; return note.count < limit }
        var body: some View { TextField("メモ", text: $note) }
    }
    """
    private static let add = "struct AddSheet: View {\n    @Environment(\\.dismiss) private var dismiss\n    var body: some View { Text(\"追加\") }\n}\n"
    private static let app = "@main struct PlantApp: App { var body: some Scene { WindowGroup { ContentView() } } }"

    private func found(_ list: String = list, add: String = add + edit, more: String = "", written: [String] = ["AddSheet.swift"]) -> [UnopenedScreenCheck.Finding] {
        UnopenedScreenCheck.findings(in: [("AddSheet.swift", add), ("ContentView.swift", list), ("More.swift", more), ("PlantApp.swift", Self.app),
                                          ("PlantRow.swift", Self.row)], written: written)
    }

    /// It is told at the screen that opens others and lists the plants, with what the new one is made with.
    @Test func aScreenThatNothingOpensIsFound() throws {
        let finding = try #require(found().first)
        #expect(found().count == 1)
        #expect(finding == .init(screen: "EditSheet", path: "AddSheet.swift",
                                 needs: ["plant: Plant", "isOpen: Binding<Bool>", "onSave: (Plant) -> Void"], opener: "ContentView.swift"))
        #expect(finding.message.contains("`EditSheet(plant: Plant, isOpen: Binding<Bool>, onSave: (Plant) -> Void)`"))
    }

    /// A preview, an extension and the screen itself do not open it.
    @Test(arguments: [
        "#Preview {\n    EditSheet(plant: .sample)\n}",
        "struct EditSheet_Previews: PreviewProvider {\n    static var previews: some View { EditSheet(plant: .sample) }\n}",
        "extension EditSheet { static let height = 200 }",
        "// EditSheet(plant: plant)",
    ])
    func whatOnlyXcodeShowsDoesNotOpenIt(more: String) { #expect(found(more: more).count == 1) }

    @Test(arguments: [
        "struct Other: View { var body: some View { Text(\"\").sheet(item: $chosen) { EditSheet(plant: $0) } } }",
        "struct Other: View { var body: some View { NavigationLink(\"\") { EditSheet(plant: plant) } } }",
        "enum Screens { static func edit(_ plant: Plant) -> some View { EditSheet(plant: plant) } }",
        "let host = UIHostingController(rootView: EditSheet(plant: plant))",
    ])
    func aScreenThatIsOpenedIsLeftAlone(more: String) { #expect(found(more: more).isEmpty) }

    /// A screen known only by its navigation title, with neither a dismiss nor a stack of its own, still counts (2026-12-25
    /// mutation audit: dropping the `.navigationTitle` branch of `isScreen` passed every test above, since all of them used
    /// a screen with `dismiss` or a `NavigationStack` instead).
    @Test func aScreenKnownOnlyByItsNavigationTitleIsFound() throws {
        let titled = "struct DetailScreen: View {\n    let plant: Plant\n    var body: some View { Text(plant.name).navigationTitle(\"詳細\") }\n}\n"
        let finding = try #require(found(add: Self.add + titled).first)
        #expect(finding.screen == "DetailScreen" && finding.opener == "ContentView.swift")
    }

    /// A part of a screen is no screen; a file the run did not write is not looked at.
    @Test func onlyTheScreensOfTheRunCount() {
        #expect(found(add: Self.add + "struct NoteLine: View { let note: String; var body: some View { Text(note) } }").isEmpty)
        #expect(found(written: ["ContentView.swift"]).isEmpty)
    }

    /// One that was there before, opened or not, is not the run's business; a new one is told as the reason the app is not done.
    @Test func aScreenFromBeforeIsLeftAlone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Unopened-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        try Data("IPHONEOS_DEPLOYMENT_TARGET = 18.0;".utf8).write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        for (name, text) in [("AddSheet.swift", Self.add + Self.edit), ("ContentView.swift", Self.list), ("PlantApp.swift", Self.app)] {
            try Data(text.utf8).write(to: root.appendingPathComponent(name))
        }
        let look = { UnopenedScreenCheck.diagnostics(rootURL: root, savedFiles: ["AddSheet.swift"], before: $0) }
        #expect(look { _ in Self.add + Self.edit }.isEmpty)
        let new = try #require(look { _ in Self.add }.first)
        #expect(new.relativePath == "ContentView.swift")
        #expect(new.asRemaining == "ContentView.swift（画面 `EditSheet`（AddSheet.swift）を開く所が、アプリのどこにもありません）")
    }

    /// The run goes on to the file that ought to open the screen, and says so at the end when it still does not.
    @Test(arguments: [true, false]) @MainActor func theRunOpensTheScreenItMade(opens: Bool) async throws {
        let edit = { (old: String, new: String) in "<<<<<<< いま\n\(old)\n=======\n\(new)\n>>>>>>> 変更後" }
        let list = "struct Plants: View { var body: some View { List { Text(\"植物\") } } }"
        let opened = "struct Plants: View { var body: some View { List { Text(\"植物\") }.sheet(isPresented: $isOpen) { EditSheet(note: note) } } }"
        let run = try await ScriptedRun(
            written: ["First.swift": [edit("let first = 1", "struct EditSheet: View {\n    @Environment(\\.dismiss) private var dismiss\n    let note: String\n    var body: some View { Text(note) }\n}")],
                      "Second.swift": [edit("let second = 1", list), edit(list, opens ? opened : list + "\nlet second = 2")]],
            checked: ["OK", "OK"], iPhone: true)
        let asked = await run.model.instructions(for: "Second.swift")
        #expect(asked.count == 2 && asked.last?.contains("`EditSheet(note: String)` を開く操作") == true)
        #expect(run.good == true && run.text("Second.swift").contains("EditSheet(note: note)") == opens)
        #expect(run.reports.last?.contains("画面 `EditSheet`（First.swift）を開く所が、アプリのどこにもありません") == !opens)
    }
}

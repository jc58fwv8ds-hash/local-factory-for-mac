import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24: a memo typed for a new plant was not in the list, and gone when the app was ended soon after.
@Suite struct LostObjectChangeCheckTests {
    private static let store = """
    @Observable final class Store {
        let container: ModelContainer
        var isReady: Bool
        var plants: [Plant] {
            let context = ModelContext(container)
            return (try? context.fetch(FetchDescriptor<Plant>())) ?? []
        }
        var shared: [Plant] { (try? container.mainContext.fetch(FetchDescriptor<Plant>())) ?? [] }
        func plant(named name: String) -> Plant? {
            let context = ModelContext(container)
            return try? context.fetch(FetchDescriptor<Plant>()).first { $0.name == name }
        }
        func add(name: String) {
            let context = ModelContext(container)
            context.insert(Plant(name: name))
            try? context.save()
        }
    }
    """
    private let lenders = LostObjectChangeCheck.lenders(in: [store])

    private func found(_ action: String) -> [LostObjectChangeCheck.Finding] {
        LostObjectChangeCheck.findings(in: "Add.swift", "Button(\"追加\") {\n\(action)\ntry? modelContext.save()\n}\nfunc other() { plant.name = \"\" }", lenders: lenders)
    }

    @Test func onlyWhatMakesItsOwnContextIsALender() { #expect(lenders == ["plants", "plant"]) }

    @Test func theMemoOfThePlantAppIsFound() throws {
        let memo = found("if let plant = store.plants.last {\n    plant.note = note\n}")
        #expect(memo == [.init(path: "Add.swift", line: 3, source: "store.plants", object: "plant", property: "note")])
        #expect(try #require(memo.first).message.contains("`try? plant.modelContext?.save()`"))
    }

    @Test(arguments: [
        "let plant = store.plants[0]\nplant.note = note",
        "guard let plant = store.plants.first(where: { $0.id == id }) else { return }\nplant.note = note",
        "if isNew, let plant = store.plants.last(where: { $0.id == id }) { plant.count += 1 }",
        "if let plant = self.store.plant(named: name) { plant.note = note }",
        "store.plants.last?.note = note",
    ])
    func aChangeThatIsNotSavedIsFound(action: String) { #expect(found(action).count == 1) }

    @Test(arguments: [
        "if let plant = store.plants.last {\n    plant.note = note\n    try? plant.modelContext?.save()\n}",
        "if let plant = store.plants.last { print(plant.note == note) }",
        "if let plant = store.plants.last { context.insert(plant); plant.note = note }",
        "if let plant = store.shared.last { plant.note = note }",
        "if let plant = plants.last { plant.note = note }",
        "if let plant = store.plants.last { print(plant) }\nchosen.note = note",
        "let count = store.plants.count\nisFull = count == 3",
    ])
    func aChangeThatIsSavedOrNoneIsLeftAlone(action: String) { #expect(found(action).isEmpty) }

    /// `diagnostics(rootURL:savedFiles:before:)`, the entry point production code calls (`FileChangeAutopilot+StaticChecks.swift`),
    /// had no test of its own (2026-12-25 mutation audit): removing its "only when this run added one" guard passed every test
    /// above, since none of them went through `diagnostics` rather than the lower-level `findings`.
    @Test func diagnosticsOnlyReportsWhatThisRunAdded() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lost-object-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ name: String, _ text: String, in folder: String = "App") throws { try text.write(to: root.appendingPathComponent("\(folder)/\(name)"), atomically: true, encoding: .utf8) }
        try write("project.pbxproj", "IPHONEOS_DEPLOYMENT_TARGET = 17.0;", in: "App.xcodeproj")
        try write("Store.swift", Self.store)
        let unsaved = "Button(\"追加\") {\nif let plant = store.plants.last {\n    plant.note = note\n}\ntry? modelContext.save()\n}\n"
        try write("Add.swift", unsaved)

        // Not in savedFiles: this run did not touch it, so it is not reported even though the pattern is there.
        #expect(LostObjectChangeCheck.diagnostics(rootURL: root, savedFiles: [], before: { _ in nil }).isEmpty)

        // In savedFiles, and `before` already had the same count of the pattern: not something this run introduced.
        #expect(LostObjectChangeCheck.diagnostics(rootURL: root, savedFiles: ["App/Add.swift"], before: { _ in unsaved }).isEmpty)

        // In savedFiles, and `before` had none of the pattern (or did not exist): this run introduced it.
        let found = LostObjectChangeCheck.diagnostics(rootURL: root, savedFiles: ["App/Add.swift"], before: { _ in nil })
        #expect(found.count == 1 && found.first?.relativePath == "App/Add.swift")
    }
}

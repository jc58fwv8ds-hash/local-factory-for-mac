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
}

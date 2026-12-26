import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26: all three shapes below were confirmed on real evidence (iOS Simulator runs + direct SQLite reads of
/// the installed app's own SwiftData store, or an earlier equivalent) before writing this check. See
/// PerCallContextMutateCheck's own doc comment for the full account of each.
@Suite struct PerCallContextMutateCheckTests {
    private func found(_ text: String) -> [PerCallContextMutateCheck.Finding] {
        PerCallContextMutateCheck.findings(in: [("Models/Plant.swift", text)])
    }

    /// `water(plant:)`'s own shape, verbatim: mutate the parameter, then insert it.
    @Test func mutateThenInsertIsFound() throws {
        let text = """
        final class Store {
            func water(plant: Plant) {
                let context = ModelContext(container)
                plant.lastWatered = Date()
                context.insert(plant)
                try? context.save()
            }
        }
        """
        let finding = try #require(found(text).first)
        #expect(finding.identifierName == "plant" && finding.property == "lastWatered")
        #expect(finding.message.contains("実際には保存されません"))
    }

    /// `updateNote(plant:note:)`'s own shape, verbatim: insert the parameter, then mutate it.
    @Test func insertThenMutateIsFound() throws {
        let text = """
        final class Store {
            func updateNote(plant: Plant, note: String) {
                let context = ModelContext(container)
                context.insert(plant)
                plant.note = note
                try? context.save()
            }
        }
        """
        let finding = try #require(found(text).first)
        #expect(finding.identifierName == "plant" && finding.property == "note")
    }

    /// `EditPlantSheet`'s own shape, verbatim: a view's own stored property (never a function parameter, never
    /// inserted at all) mutated inside a button's trailing closure within `var body`.
    @Test func mutatingAViewsOwnStoredPropertyWithNoInsertAtAllIsFound() throws {
        let text = """
        struct EditPlantSheet: View {
            let plant: Plant
            @Environment(\\.store) private var store
            @State private var name: String = ""
            var body: some View {
                Form {
                    Button("保存") {
                        let context = ModelContext(store.container)
                        plant.name = name
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        """
        let finding = try #require(found(text).first)
        #expect(finding.identifierName == "plant" && finding.property == "name")
    }

    /// `add(name:interval:)`'s own shape: the inserted value is a local, brand-new object, never mutated after
    /// construction, so nothing here is "a change to something fetched from elsewhere."
    @Test func mutatingANewlyCreatedLocalValueIsNotFlagged() {
        let text = """
        func add(name: String, interval: Int) {
            let context = ModelContext(container)
            let plant = Plant(name: name, interval: interval, lastWatered: Date())
            context.insert(plant)
            try? context.save()
        }
        """
        #expect(found(text).isEmpty)
    }

    /// `migrateIfNeeded(container:)`'s own shape: the mutated value is a `for`-loop binding over this very
    /// context's own `fetch`, not a parameter or captured property.
    @Test func mutatingValuesFetchedByTheSameContextInALoopIsNotFlagged() {
        let text = """
        static func migrateIfNeeded(container: ModelContainer) {
            let context = ModelContext(container)
            let plants = try! context.fetch(FetchDescriptor<Plant>())
            for plant in plants {
                plant.waterIntervalHours *= 24
            }
            try! context.save()
        }
        """
        #expect(found(text).isEmpty)
    }

    /// The safe form of a "rename by id" function: it fetches its own tracked copy through this context and
    /// mutates and inserts *that*, never the `plant` parameter itself (which is never changed here).
    @Test func mutatingAValueFetchedByTheSameContextIsNotFlagged() {
        let text = """
        func rename(plant: Plant, to name: String) {
            let context = ModelContext(container)
            guard let tracked = try? context.fetch(FetchDescriptor<Plant>()).first(where: { $0.id == plant.id }) else { return }
            tracked.name = name
            try? context.save()
        }
        """
        #expect(found(text).isEmpty)
    }

    /// No ModelContext at all: unrelated.
    @Test func noModelContextIsNotFlagged() {
        let text = """
        func rename(plant: Plant, to name: String) {
            plant.name = name
        }
        """
        #expect(found(text).isEmpty)
    }

    /// A context that is declared but never reaches a `save()` call at all is a different, incomplete shape this
    /// check does not claim to cover.
    @Test func noSaveCallIsNotFlagged() {
        let text = """
        func adopt(plant: Plant) {
            let context = ModelContext(container)
            plant.name = "x"
        }
        """
        #expect(found(text).isEmpty)
    }
}

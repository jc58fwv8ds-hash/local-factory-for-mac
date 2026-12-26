import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26: both shapes below were confirmed on real evidence before writing this check. `water(plant:)`
/// (mutate-then-insert) was confirmed with a real iOS Simulator run — tapping 「水をあげた」, then reading
/// `ZPLANT.ZLASTWATERED` directly from the installed app's own SwiftData SQLite store before and after (with a wait
/// between), found the exact same timestamp: the tap did nothing. `updateNote(plant:note:)` (insert-then-mutate)
/// was confirmed earlier (2026-12-26, candidate2-demo, real device build-and-run, stage 2 of 3) the same way: both
/// notes came back empty after save.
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
        #expect(finding.functionName == "water" && finding.parameterName == "plant" && finding.property == "lastWatered")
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
        #expect(finding.functionName == "updateNote" && finding.parameterName == "plant" && finding.property == "note")
    }

    /// `add(name:interval:)`'s own shape: the inserted/mutated value is a local, brand-new object, never a parameter.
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

    /// The safe form of a "rename by id" function: it fetches its own tracked copy through this context and
    /// mutates and inserts *that*, never the `plant` parameter itself (which is never inserted or changed here).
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

    /// Inserting the parameter without ever mutating a property of it (and no save call reached) is a different
    /// shape this check does not claim to cover.
    @Test func insertingWithoutMutatingIsNotFlagged() {
        let text = """
        func adopt(plant: Plant) {
            let context = ModelContext(container)
            context.insert(plant)
        }
        """
        #expect(found(text).isEmpty)
    }
}

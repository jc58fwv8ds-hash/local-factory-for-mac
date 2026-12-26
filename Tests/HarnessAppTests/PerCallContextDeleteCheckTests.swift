import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26: confirmed via a real iOS Simulator run (not Local Factory itself — the redo-26 generated app, built
/// and installed directly) before writing this check. `Store.delete(plant:)`, called from the duplicate/unconfirmed
/// swipe button DuplicateSwipeActionCheck already flags, made the row vanish from the list at once with no
/// confirmation — looking like a successful silent delete — but relaunching the app brought the same plant straight
/// back. The delete never actually persisted: `ModelContext(container)` is a fresh context each call, `plant` came
/// from a different one (`store.plants`'s own per-call context), and `context.delete(plant)` on an object this
/// context never fetched or inserted is a no-op that `try? context.save()` never reports.
@Suite struct PerCallContextDeleteCheckTests {
    private func found(_ text: String) -> [PerCallContextDeleteCheck.Finding] {
        PerCallContextDeleteCheck.findings(in: [("Models/Plant.swift", text)])
    }

    /// The real incident's own shape, verbatim from the evidence file.
    @Test func theIncidentItselfIsFound() throws {
        let text = """
        @Observable
        final class Store {
            let container: ModelContainer
            func delete(plant: Plant) {
                let context = ModelContext(container)
                context.delete(plant)
                try? context.save()
            }
        }
        """
        let finding = try #require(found(text).first)
        #expect(finding.functionName == "delete" && finding.contextName == "context" && finding.parameterName == "plant")
        #expect(finding.message.contains("次に起動すると元に戻ります"))
    }

    /// The safe form: the object to delete is fetched (or inserted) through the very context that will delete it,
    /// not handed in as a parameter from somewhere else.
    @Test func deletingSomethingFetchedByTheSameContextIsNotFlagged() {
        let text = """
        func delete(id: UUID) {
            let context = ModelContext(container)
            guard let plant = try? context.fetch(FetchDescriptor<Plant>()).first(where: { $0.id == id }) else { return }
            context.delete(plant)
            try? context.save()
        }
        """
        #expect(found(text).isEmpty)
    }

    /// Re-attaching the parameter to this context first (`insert`) before deleting it is the other safe form.
    @Test func insertingTheParameterFirstIsNotFlagged() {
        let text = """
        func delete(plant: Plant) {
            let context = ModelContext(container)
            context.insert(plant)
            context.delete(plant)
            try? context.save()
        }
        """
        #expect(found(text).isEmpty)
    }

    /// A function with no ModelContext at all (plain in-memory removal) is unrelated.
    @Test func noModelContextIsNotFlagged() {
        let text = """
        func delete(plant: Plant) {
            items.removeAll { $0 == plant }
        }
        """
        #expect(found(text).isEmpty)
    }

    /// Deleting something other than one of the function's own parameters (a local, already-tracked value) is fine.
    @Test func deletingALocalValueIsNotFlagged() {
        let text = """
        func reset() {
            let context = ModelContext(container)
            let placeholder = Plant(name: "", interval: 1)
            context.insert(placeholder)
            context.delete(placeholder)
            try? context.save()
        }
        """
        #expect(found(text).isEmpty)
    }

    /// `water(plant:)`'s own shape (mutate + insert, no delete) is a different pattern and stays silent here.
    @Test func mutatingAndInsertingWithoutDeletingIsNotFlagged() {
        let text = """
        func water(plant: Plant) {
            let context = ModelContext(container)
            plant.lastWatered = Date()
            context.insert(plant)
            try? context.save()
        }
        """
        #expect(found(text).isEmpty)
    }
}

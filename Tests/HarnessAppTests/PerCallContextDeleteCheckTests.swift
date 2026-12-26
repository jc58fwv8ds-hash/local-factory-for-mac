import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26: confirmed via a real iOS Simulator run (not Local Factory itself — the redo-26 generated app, built
/// and installed directly) before writing this check. `Store.delete(plant:)`, called from the duplicate/unconfirmed
/// swipe button DuplicateSwipeActionCheck already flags, made the row vanish from the list at once with no
/// confirmation — looking like a successful silent delete — but relaunching the app brought the same plant straight
/// back. The delete never actually persisted: `ModelContext(container)` is a fresh context each call, `plant` came
/// from a different one (`store.plants`'s own per-call context), and `context.delete(plant)` on an object this
/// context never fetched or created is a no-op that `try? context.save()` never reports.
///
/// 2026-12-26, a second confirmation on the same evidence: adding `context.insert(plant)` before the delete — the
/// check's own originally-suggested fix — does **not** help (same Simulator, same direct read of
/// `PlantStore.store`: the row was still there after a "fixed" delete that merely inserted first). Fetching the
/// same id through this context and deleting *that* result does work. The message and the check's own exclusion
/// logic were both updated to match: `insert` beforehand no longer counts as a safe form.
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
        #expect(finding.contextName == "context" && finding.identifierName == "plant")
        #expect(finding.message.contains("次に起動すると元に戻ります"))
    }

    /// `insert`ing the parameter first does **not** make the delete work (verified directly, real Simulator + a
    /// direct read of the installed app's own SwiftData store: the row was still in the database afterward), so
    /// the check must still flag this form — the opposite of what an earlier, unverified version of this check
    /// assumed.
    @Test func insertingTheParameterFirstIsStillFoundBecauseItDoesNotActuallyFix() throws {
        let text = """
        func delete(plant: Plant) {
            let context = ModelContext(container)
            context.insert(plant)
            context.delete(plant)
            try? context.save()
        }
        """
        let finding = try #require(found(text).first)
        #expect(finding.identifierName == "plant")
        #expect(finding.message.contains("insert(plant)` してから削除しても保存されません"))
    }

    /// The safe form, verified directly (same method as above): the object to delete is fetched through the very
    /// context that will delete it, not handed in as a parameter from somewhere else — the row was really gone
    /// from the database afterward.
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

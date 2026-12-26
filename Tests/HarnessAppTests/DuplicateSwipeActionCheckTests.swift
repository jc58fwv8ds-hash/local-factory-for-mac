import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-26, redo-26 (eden-clone-wt-96, real-use evidence): confirmed against the actual evidence files
/// (~/local-factory-evidence-20261224/accept/diag/watch-redo-26.log.snaps/101900.298_…PlantRowView.swift and
/// 101918.794_…ContentView.swift) before this check was written — PlantRowView already has its own
/// `.swipeActions(edge: .trailing)` calling `onDelete(plant)` (wired by the parent to a confirmation dialog), and
/// ContentView wraps the same `PlantRowView(...)` call with a second `.swipeActions(edge: .trailing)` calling
/// `store.delete(plant:)` directly, with no confirmation of its own.
@Suite struct DuplicateSwipeActionCheckTests {
    private let plantRowView = """
    struct PlantRowView: View {
        let plant: Plant
        let onWater: () -> Void
        let onDelete: (Plant) -> Void
        let onEdit: (Plant) -> Void
        var body: some View {
            HStack { Text(plant.title) }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { onDelete(plant) } label: { Label("削除", systemImage: "trash") }
                }
                .swipeActions(edge: .leading) {
                    Button { onEdit(plant) } label: { Label("編集", systemImage: "pencil") }
                }
        }
    }
    """

    private func found(_ contentView: String) -> [DuplicateSwipeActionCheck.Finding] {
        DuplicateSwipeActionCheck.findings(in: [("Views/PlantRowView.swift", plantRowView), ("ContentView.swift", contentView)])
    }

    /// The real incident's own shape: the same row wrapped with a second, unconfirmed delete swipe.
    @Test func aSecondSwipeActionsWrappedAroundARowThatAlreadyHasOneIsFound() throws {
        let contentView = """
        struct ContentView: View {
            var body: some View {
                List {
                    ForEach(plants) { plant in
                        PlantRowView(plant: plant) {
                            store.water(plant: plant)
                        } onDelete: { plant in
                            plantToDelete = plant
                        } onEdit: { plant in
                            editingPlant = plant
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.delete(plant: plant)
                            } label: {
                                Label("削除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        """
        let finding = try #require(found(contentView).first)
        #expect(finding.path == "ContentView.swift" && finding.viewName == "PlantRowView")
        #expect(finding.message.contains("PlantRowView") && finding.message.contains("確認なしで削除"))
    }

    /// The correct, overwhelmingly common form: the row is used with only its own callbacks, no extra `.swipeActions`.
    @Test func aRowUsedWithOnlyItsOwnCallbacksIsNotFlagged() {
        let contentView = """
        struct ContentView: View {
            var body: some View {
                List {
                    ForEach(plants) { plant in
                        PlantRowView(plant: plant) {
                            store.water(plant: plant)
                        } onDelete: { plant in
                            plantToDelete = plant
                        } onEdit: { plant in
                            editingPlant = plant
                        }
                    }
                }
            }
        }
        """
        #expect(found(contentView).isEmpty)
    }

    /// A `.swipeActions` on some other, unrelated view (not one that manages its own) is not this incident's shape.
    @Test func swipeActionsOnAViewThatDoesNotManageItsOwnIsNotFlagged() {
        let contentView = """
        struct ContentView: View {
            var body: some View {
                List {
                    ForEach(plants) { plant in
                        Text(plant.title)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { store.delete(plant: plant) } label: { Label("削除", systemImage: "trash") }
                            }
                    }
                }
            }
        }
        """
        #expect(found(contentView).isEmpty)
    }
}

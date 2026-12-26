import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-26, real-use test B: asked 「スワイプで削除できればいい」, the generated row's `.swipeActions` destructive
/// button, labelled 「削除」 with a trash icon, called `onEdit()` — pressing it opened the edit sheet, not delete.
/// Deliberately narrow (監督判断): checked against 35 real historical forms of this exact row from the evidence
/// folder before being wired in — 34 correct forms (direct `onDelete(plant)`, or deferring to a confirmation
/// dialog/alert with `isDeleting = true` and no edit-sounding call at all) and the one real incident; only the
/// incident matched. These tests cover the same shapes.
@Suite struct EditOnlyDeleteSwipeCheckTests {
    private func row(_ swipeBody: String) -> String {
        """
        struct PlantRowView: View {
            let plant: Plant
            let onEdit: () -> Void
            let onDelete: (Plant) -> Void
            @State private var isDeleting = false
            var body: some View {
                HStack { Text(plant.title) }
                    .padding()
                    .swipeActions(edge: .trailing) {
        \(swipeBody)
                    }
            }
        }
        """
    }

    private func found(_ text: String) -> [EditOnlyDeleteSwipeCheck.Finding] { EditOnlyDeleteSwipeCheck.findings(in: [("Row.swift", text)]) }

    /// The real incident's own shape.
    @Test func theIncidentItselfIsFound() throws {
        let swipe = """
                    Button(role: .destructive) {
                        onEdit()
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        let finding = try #require(found(row(swipe)).first)
        #expect(finding.path == "Row.swift" && finding.line == 10)
        #expect(finding.message.contains("onEdit") && finding.message.contains("削除"))
    }

    /// The overwhelmingly common correct form: the swipe button deletes directly.
    @Test func aButtonThatActuallyDeletesIsNotFlagged() {
        let swipe = """
                    Button(role: .destructive) {
                        onDelete(plant)
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }

    /// Deferred to a confirmation dialog (LostConfirmationCheck's own territory): no edit-sounding call at all, so
    /// this check — which only fires when an edit-sounding call is present — must stay silent.
    @Test func aButtonThatOnlyOpensAConfirmationIsNotFlagged() {
        let swipe = """
                    Button(role: .destructive) {
                        isDeleting = true
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }

    /// Calls both — a delete-sounding call anywhere in the button clears it, even if an edit-sounding name also appears.
    @Test func aButtonThatAlsoCallsSomethingDeleteLikeIsNotFlagged() {
        let swipe = """
                    Button(role: .destructive) {
                        store.delete(plant)
                        onEdit()
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }

    /// An edit-sounding word that is not itself a call (an assignment, not `onEdit(` or similar) does not count.
    @Test func anEditSoundingAssignmentRatherThanACallIsNotFlagged() {
        let swipe = """
                    Button(role: .destructive) {
                        showEditSheet = true
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }

    /// Without `role: .destructive` this is not a delete-swipe button at all (a different, unrelated action).
    @Test func aNonDestructiveButtonIsNotFlaggedEvenIfItCallsEdit() {
        let swipe = """
                    Button("メモ") {
                        onEdit()
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }

    /// 2026-12-26, eden-clone-wt-96 (source read): a plainly-named edit call with no "on" prefix is the same
    /// incident shape and must still be found.
    @Test func aPlainlyNamedEditCallWithNoOnPrefixIsFound() throws {
        let swipe = """
                    Button(role: .destructive) {
                        editPlant()
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        #expect(found(row(swipe)).count == 1)
    }

    /// The same gap, the other direction: a plainly-named delete call with no "on" prefix must still clear the
    /// finding, the same as `onDelete(plant)` does — this is the false-positive `on?` (vs `(?:on)?`) would have
    /// caused once editLikeCall was widened to match plain names too.
    @Test func aButtonThatCallsAPlainlyNamedDeleteIsNotFlagged() {
        let swipe = """
                    Button(role: .destructive) {
                        deletePlant()
                        editPlant()
                    } label: {
                        Label("削除", systemImage: "trash")
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }

    /// `role: .destructive` without a 削除/Delete label is some other destructive action, not this incident's shape.
    @Test func aDestructiveButtonLabelledSomethingElseIsNotFlagged() {
        let swipe = """
                    Button(role: .destructive) {
                        onEdit()
                    } label: {
                        Label("片付ける", systemImage: "tray")
                    }
        """
        #expect(found(row(swipe)).isEmpty)
    }
}

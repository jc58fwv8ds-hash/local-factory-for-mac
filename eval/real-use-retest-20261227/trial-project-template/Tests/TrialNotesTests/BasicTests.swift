import Testing
@testable import TrialNotes

struct BasicTests {
    @Test func addingANoteMakesItAppearInTheList() {
        let store = NoteStore()
        store.add(Note(text: "hello"))
        #expect(store.list().count == 1)
    }

    @Test func pinnedCountReflectsPinnedNotes() {
        var pinned = Note(text: "pinned")
        pinned.isPinned = true
        #expect(NoteSummary.pinnedCount([pinned, Note(text: "unpinned")]) == 1)
    }
}

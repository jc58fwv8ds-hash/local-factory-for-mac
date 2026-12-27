import Testing
@testable import TaskBoard

/// These describe the feature requested in the task's instruction (search/filter on TaskStore).
/// They fail on the baseline code (no such methods exist yet) and must pass after the model's edit.
struct FilterTests {
    private func sample() -> TaskStore {
        let store = TaskStore()
        store.add(title: "Buy milk", tags: ["errand"])
        store.add(title: "Buy bread", tags: ["errand", "urgent"])
        store.add(title: "Walk dog", tags: ["pet"])
        store.add(title: "Call mom", tags: [])
        return store
    }

    @Test func matchingTitleIsCaseInsensitiveSubstring() {
        let store = sample()
        let hits = store.tasks(matchingTitle: "buy")
        #expect(Set(hits.map(\.title)) == Set(["Buy milk", "Buy bread"]))
    }

    @Test func matchingTitleWithNoHitsReturnsEmpty() {
        let store = sample()
        #expect(store.tasks(matchingTitle: "zzz").isEmpty)
    }

    @Test func matchingTitleWithEmptyQueryReturnsAll() {
        let store = sample()
        #expect(store.tasks(matchingTitle: "").count == 4)
    }

    @Test func withTagReturnsOnlyTasksCarryingThatExactTag() {
        let store = sample()
        let hits = store.tasks(withTag: "errand")
        #expect(Set(hits.map(\.title)) == Set(["Buy milk", "Buy bread"]))
    }

    @Test func withTagThatNoTaskHasReturnsEmpty() {
        let store = sample()
        #expect(store.tasks(withTag: "nonexistent").isEmpty)
    }
}

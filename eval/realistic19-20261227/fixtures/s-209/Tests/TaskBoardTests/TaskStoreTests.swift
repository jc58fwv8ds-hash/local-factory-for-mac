import Testing
@testable import TaskBoard

struct TaskStoreTests {
    @Test func addingAppendsWithIncrementingIDs() {
        let store = TaskStore()
        let first = store.add(title: "Buy milk")
        let second = store.add(title: "Walk dog")
        #expect(first.id == 1)
        #expect(second.id == 2)
        #expect(store.tasks.map(\.title) == ["Buy milk", "Walk dog"])
    }

    @Test func removingDropsOnlyThatTask() {
        let store = TaskStore()
        let a = store.add(title: "A")
        let b = store.add(title: "B")
        store.remove(id: a.id)
        #expect(store.tasks == [b])
    }

    @Test func settingDoneTogglesOnlyThatTask() {
        let store = TaskStore()
        let a = store.add(title: "A")
        let b = store.add(title: "B")
        store.setDone(id: a.id, isDone: true)
        #expect(store.tasks.first { $0.id == a.id }?.isDone == true)
        #expect(store.tasks.first { $0.id == b.id }?.isDone == false)
    }
}

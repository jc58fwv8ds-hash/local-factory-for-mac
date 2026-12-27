public final class TaskStore {
    private var nextID = 1
    private(set) public var tasks: [Task] = []

    public init() {}

    @discardableResult
    public func add(title: String, tags: [String] = []) -> Task {
        let task = Task(id: nextID, title: title, tags: tags)
        nextID += 1
        tasks.append(task)
        return task
    }

    public func remove(id: Int) {
        tasks.removeAll { $0.id == id }
    }

    public func setDone(id: Int, isDone: Bool) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].isDone = isDone
    }
}

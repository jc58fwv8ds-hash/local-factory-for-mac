/// A support ticket. `priority` is 1 (most urgent) through 3 (normal).
public struct Ticket: Equatable {
    public let id: Int
    public let title: String
    public let priority: Int

    public init(id: Int, title: String, priority: Int) {
        self.id = id
        self.title = title
        self.priority = priority
    }
}

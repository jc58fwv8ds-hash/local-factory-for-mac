public struct Task: Equatable, Identifiable, Sendable {
    public let id: Int
    public var title: String
    public var tags: [String]
    public var isDone: Bool

    public init(id: Int, title: String, tags: [String] = [], isDone: Bool = false) {
        self.id = id
        self.title = title
        self.tags = tags
        self.isDone = isDone
    }
}

public struct Item: Sendable {
    public let name: String
    public let tags: [String]
    public init(name: String, tags: [String]) {
        self.name = name
        self.tags = tags
    }
}

public enum TagMatcher {
    // BUG: ignores the query entirely, always returns every item.
    public static func filter(_ items: [Item], query: String) -> [Item] {
        items
    }
}

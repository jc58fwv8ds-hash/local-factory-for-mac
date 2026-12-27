public struct Item: Sendable {
    public let id: String
    public let isFragile: Bool
    public init(id: String, isFragile: Bool) {
        self.id = id
        self.isFragile = isFragile
    }
}

public struct Policy: Sendable {
    public let id: String
    public let isActive: Bool
    public init(id: String, isActive: Bool) {
        self.id = id
        self.isActive = isActive
    }
}

public struct Content: Sendable {
    public let id: String
    public let isMature: Bool
    public init(id: String, isMature: Bool) {
        self.id = id
        self.isMature = isMature
    }
}

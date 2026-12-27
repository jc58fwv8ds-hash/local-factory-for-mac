public struct Restaurant: Sendable {
    public let id: String
    public let maxPartySize: Int
    public init(id: String, maxPartySize: Int) {
        self.id = id
        self.maxPartySize = maxPartySize
    }
}

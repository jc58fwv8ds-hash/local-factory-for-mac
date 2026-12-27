public struct Lender: Sendable {
    public let id: String
    public let minScoreAllowed: Int
    public init(id: String, minScoreAllowed: Int) {
        self.id = id
        self.minScoreAllowed = minScoreAllowed
    }
}

public struct Applicant: Sendable {
    public let id: String
    public let creditScore: Int
    public init(id: String, creditScore: Int) {
        self.id = id
        self.creditScore = creditScore
    }
}

public struct Claim: Sendable {
    public let id: String
    public let amountCents: Int
    public let hasManagerApproval: Bool
    public init(id: String, amountCents: Int, hasManagerApproval: Bool) {
        self.id = id
        self.amountCents = amountCents
        self.hasManagerApproval = hasManagerApproval
    }
}

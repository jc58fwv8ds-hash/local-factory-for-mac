public struct Party: Sendable {
    public let id: String
    public let size: Int
    public let hasDepositPaid: Bool
    public init(id: String, size: Int, hasDepositPaid: Bool) {
        self.id = id
        self.size = size
        self.hasDepositPaid = hasDepositPaid
    }
}

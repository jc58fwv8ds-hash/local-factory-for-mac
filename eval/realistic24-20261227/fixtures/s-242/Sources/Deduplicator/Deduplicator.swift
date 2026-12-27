public struct Order: Sendable {
    public let orderId: String
    public let customerId: String
    public let amountCents: Int
    public init(orderId: String, customerId: String, amountCents: Int) {
        self.orderId = orderId
        self.customerId = customerId
        self.amountCents = amountCents
    }
}

public enum Deduplicator {
    // BUG: no dedup at all.
    public static func dedupe(_ orders: [Order]) -> [Order] {
        orders
    }
}

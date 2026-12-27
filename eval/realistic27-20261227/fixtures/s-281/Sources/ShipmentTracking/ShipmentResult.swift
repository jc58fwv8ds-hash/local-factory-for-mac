public enum ShipmentResult: Sendable, Equatable {
    case accepted(totalCents: Int)
    case rejected(reason: String)
}

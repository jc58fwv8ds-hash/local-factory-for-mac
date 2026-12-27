public enum ReservationResult: Sendable, Equatable {
    case confirmed
    case declined(reason: String)
}

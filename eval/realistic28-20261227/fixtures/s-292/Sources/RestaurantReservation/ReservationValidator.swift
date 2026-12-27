public enum ReservationVerdict: Sendable, Equatable {
    case approved
    case rejected(reason: String)
}

public enum ReservationValidator {
    // BUG: never checks the deposit requirement at all -- only the raw capacity limit.
    public static func validate(party: Party, restaurant: Restaurant) -> ReservationVerdict {
        party.size > restaurant.maxPartySize ? .rejected(reason: "人数が多すぎます") : .approved
    }
}

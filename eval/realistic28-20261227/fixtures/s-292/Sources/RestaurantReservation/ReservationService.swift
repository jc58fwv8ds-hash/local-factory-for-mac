public enum ReservationService {
    // BUG: never consults ReservationValidator at all -- always confirms.
    public static func reserve(party: Party, restaurant: Restaurant) -> ReservationResult {
        .confirmed
    }
}

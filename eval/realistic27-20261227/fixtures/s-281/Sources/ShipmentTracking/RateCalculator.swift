public enum RateCalculator {
    // BUG: flat rate, ignores fragility entirely -- no surcharge is ever added.
    public static func baseRate(for item: Item) -> Int {
        1000
    }

    // BUG: always false -- fragile items are never flagged as needing insurance.
    public static func requiresInsurance(for item: Item) -> Bool {
        false
    }
}

public enum PartySizeClassifier {
    // BUG: always false -- large parties (8+) are never flagged as requiring a deposit.
    public static func requiresDeposit(for party: Party) -> Bool {
        false
    }
}

public enum ClaimRiskClassifier {
    // BUG: always false -- high-value claims (500000+ cents) are never flagged as
    // requiring manager approval.
    public static func requiresManagerApproval(for claim: Claim) -> Bool {
        false
    }
}

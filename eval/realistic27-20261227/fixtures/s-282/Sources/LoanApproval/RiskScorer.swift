public enum RiskTier: Sendable, Equatable {
    case standard, high
}

public enum RiskScorer {
    // BUG: always .standard -- low credit scores are never flagged as high risk.
    public static func tier(for applicant: Applicant) -> RiskTier {
        .standard
    }

    // BUG: always false -- high-risk applicants are never flagged as needing a cosigner.
    public static func requiresCosigner(for applicant: Applicant) -> Bool {
        false
    }
}

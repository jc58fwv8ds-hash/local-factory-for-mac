public enum ValidationOutcome: Sendable, Equatable {
    case approved
    case rejected(reason: String)
}

public enum ApprovalValidator {
    // BUG: never checks the cosigner requirement at all -- only the raw score threshold.
    public static func validate(applicant: Applicant, lender: Lender, hasCosigner: Bool) -> ValidationOutcome {
        applicant.creditScore < lender.minScoreAllowed ? .rejected(reason: "スコア不足です") : .approved
    }
}

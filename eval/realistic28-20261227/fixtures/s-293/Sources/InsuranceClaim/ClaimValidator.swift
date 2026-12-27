public enum ClaimVerdict: Sendable, Equatable {
    case approved
    case rejected(reason: String)
}

public enum ClaimValidator {
    // BUG: never checks the manager-approval requirement at all -- only policy status.
    public static func validate(claim: Claim, policy: Policy) -> ClaimVerdict {
        policy.isActive ? .approved : .rejected(reason: "保険契約が無効です")
    }
}

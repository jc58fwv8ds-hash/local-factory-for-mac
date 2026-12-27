public enum ClaimService {
    // BUG: never consults ClaimValidator at all -- always approves.
    public static func submit(claim: Claim, policy: Policy) -> ClaimResult {
        .approved
    }
}

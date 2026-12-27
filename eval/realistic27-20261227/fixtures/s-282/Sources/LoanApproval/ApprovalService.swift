public enum ApprovalService {
    // BUG: never consults ApprovalValidator at all -- always accepts.
    public static func apply(applicant: Applicant, lender: Lender, hasCosigner: Bool) -> ApprovalResult {
        .accepted
    }
}

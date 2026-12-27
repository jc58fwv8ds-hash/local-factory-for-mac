public enum ApprovalSummary {
    public static func acceptedCount(_ results: [ApprovalResult]) -> Int {
        results.filter {
            if case .accepted = $0 { return true }
            return false
        }.count
    }
}

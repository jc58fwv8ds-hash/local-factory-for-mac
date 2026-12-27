public enum ClaimSummary {
    public static func approvedCount(_ results: [ClaimResult]) -> Int {
        results.filter {
            if case .approved = $0 { return true }
            return false
        }.count
    }
}

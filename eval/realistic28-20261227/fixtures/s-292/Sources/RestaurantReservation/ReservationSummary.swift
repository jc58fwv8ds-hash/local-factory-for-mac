public enum ReservationSummary {
    public static func confirmedCount(_ results: [ReservationResult]) -> Int {
        results.filter {
            if case .confirmed = $0 { return true }
            return false
        }.count
    }
}

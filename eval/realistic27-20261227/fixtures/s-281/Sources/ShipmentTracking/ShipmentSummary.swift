public enum ShipmentSummary {
    public static func acceptedCount(_ results: [ShipmentResult]) -> Int {
        results.filter {
            if case .accepted = $0 { return true }
            return false
        }.count
    }
}

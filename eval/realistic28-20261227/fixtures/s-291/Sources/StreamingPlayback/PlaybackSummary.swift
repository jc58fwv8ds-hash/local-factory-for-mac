public enum PlaybackSummary {
    public static func allowedCount(_ results: [PlaybackResult]) -> Int {
        results.filter {
            if case .allowed = $0 { return true }
            return false
        }.count
    }
}

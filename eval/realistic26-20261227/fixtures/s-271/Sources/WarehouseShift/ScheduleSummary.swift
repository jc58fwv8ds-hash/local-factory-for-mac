public enum ScheduleSummary {
    /// Counts how many of `ids` are currently staffed (assigned to someone).
    public static func staffedCount(_ ids: [String], board: ShiftBoard) -> Int {
        ids.filter { board.assignedWorker(for: $0) != nil }.count
    }
}

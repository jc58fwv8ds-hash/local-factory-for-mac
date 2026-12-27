public enum DeskSummary {
    /// Counts how many of `ids` currently have an agent actively assigned.
    public static func activeCount(_ ids: [String], board: DeskBoard) -> Int {
        ids.filter { board.assignedAgent(for: $0) != nil }.count
    }
}

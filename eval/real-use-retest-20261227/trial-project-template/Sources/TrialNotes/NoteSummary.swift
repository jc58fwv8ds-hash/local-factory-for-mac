public enum NoteSummary {
    public static func pinnedCount(_ notes: [Note]) -> Int {
        notes.filter(\.isPinned).count
    }
}

public enum GarageSummary {
    /// Counts how many of `ids` currently have a vehicle parked.
    public static func occupiedCount(_ ids: [String], board: GarageBoard) -> Int {
        ids.filter { board.occupant(of: $0) != nil }.count
    }
}

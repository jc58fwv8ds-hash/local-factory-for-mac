public struct GarageService: Sendable {
    public private(set) var board: GarageBoard
    public private(set) var waitlist: WaitlistQueue

    public init(board: GarageBoard, waitlist: WaitlistQueue) {
        self.board = board
        self.waitlist = waitlist
    }

    public mutating func requestSpot(spotID: String, vehicle: Vehicle) {
        waitlist.waitFor(spotID: spotID, vehicle: vehicle)
    }

    // BUG: when a spot is vacated, waiting vehicles are ignored entirely --
    // the spot always goes back to "空き" even if a vehicle that fits is waiting.
    public mutating func vacate(spotID: String) {
        board.clear(spotID: spotID)
    }
}

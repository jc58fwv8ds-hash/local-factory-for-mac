public struct ShiftScheduler: Sendable {
    public private(set) var board: ShiftBoard
    public private(set) var substitutes: SubstituteQueue

    public init(board: ShiftBoard, substitutes: SubstituteQueue) {
        self.board = board
        self.substitutes = substitutes
    }

    public mutating func requestSubstitute(shiftID: String, worker: Worker) {
        substitutes.waitFor(shiftID: shiftID, worker: worker)
    }

    // BUG: when a shift is released, substitutes waiting for it are ignored --
    // the shift always goes back to "空き" even if someone is waiting to cover it.
    public mutating func releaseShift(shiftID: String) {
        board.clear(shiftID: shiftID)
    }
}

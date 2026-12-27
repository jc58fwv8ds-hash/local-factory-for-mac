public struct ShiftBoard: Sendable {
    private var assignment: [String: Worker]
    public init(assignment: [String: Worker] = [:]) { self.assignment = assignment }

    public func assignedWorker(for shiftID: String) -> Worker? {
        assignment[shiftID]
    }

    public mutating func assign(shiftID: String, to worker: Worker) {
        assignment[shiftID] = worker
    }

    public mutating func clear(shiftID: String) {
        assignment.removeValue(forKey: shiftID)
    }

    // BUG: never mentions how many substitutes are waiting for this shift.
    public func status(for shiftID: String, substitutes: SubstituteQueue) -> String {
        if let worker = assignment[shiftID] {
            return "勤務中（\(worker.id)）"
        }
        return "空き"
    }
}

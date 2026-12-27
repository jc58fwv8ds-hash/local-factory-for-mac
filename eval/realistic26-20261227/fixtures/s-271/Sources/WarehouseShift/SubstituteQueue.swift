/// Workers waiting to cover a shift, per shift id, FIFO.
public struct SubstituteQueue: Sendable {
    private var waiting: [String: [Worker]] = [:]

    public init() {}

    public mutating func waitFor(shiftID: String, worker: Worker) {
        waiting[shiftID, default: []].append(worker)
    }

    public func waitCount(for shiftID: String) -> Int {
        waiting[shiftID]?.count ?? 0
    }

    public func nextInLine(for shiftID: String) -> Worker? {
        waiting[shiftID]?.first
    }

    @discardableResult
    public mutating func popNext(for shiftID: String) -> Worker? {
        guard var list = waiting[shiftID], !list.isEmpty else { return nil }
        let next = list.removeFirst()
        waiting[shiftID] = list
        return next
    }
}

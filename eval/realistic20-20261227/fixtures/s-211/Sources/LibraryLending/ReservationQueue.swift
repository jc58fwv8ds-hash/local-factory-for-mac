/// Per-ISBN FIFO wait list of members wanting a book that is currently on loan.
public final class ReservationQueue {
    private var queues: [String: [String]] = [:]

    public init() {}

    /// Adds `memberID` to the end of the line for `isbn`. Returns `false` (and does not add a
    /// duplicate entry) if that member is already waiting for that book.
    @discardableResult
    public func reserve(isbn: String, memberID: String) -> Bool {
        var list = queues[isbn, default: []]
        guard !list.contains(memberID) else { return false }
        list.append(memberID)
        queues[isbn] = list
        return true
    }

    /// The member at the front of the line for `isbn`, if anyone is waiting.
    public func nextInLine(for isbn: String) -> String? {
        queues[isbn]?.first
    }

    /// Removes and returns the member at the front of the line for `isbn`.
    @discardableResult
    public func popNext(for isbn: String) -> String? {
        guard var list = queues[isbn], !list.isEmpty else { return nil }
        let next = list.removeFirst()
        queues[isbn] = list.isEmpty ? nil : list
        return next
    }
}

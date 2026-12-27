/// A work queue for support tickets.
public final class TicketQueue {
    private var tickets: [Ticket] = []

    public init() {}

    /// BUG: accepts any priority value, even outside the valid 1...3 range.
    @discardableResult
    public func enqueue(_ ticket: Ticket) -> Bool {
        tickets.append(ticket)
        return true
    }

    /// BUG: always returns tickets in plain FIFO order, ignoring priority.
    public func dequeueNext() -> Ticket? {
        guard !tickets.isEmpty else { return nil }
        return tickets.removeFirst()
    }

    public var count: Int { tickets.count }
}

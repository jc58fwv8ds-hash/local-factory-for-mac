/// Tracks which member currently holds each book.
public final class LoanService {
    private var loans: [String: String] = [:]
    private let reservationQueue: ReservationQueue

    public init(reservationQueue: ReservationQueue) {
        self.reservationQueue = reservationQueue
    }

    /// Checks `isbn` out to `memberID`. Fails (returns `false`, no state change) if it is
    /// already on loan to someone.
    @discardableResult
    public func checkOut(isbn: String, to memberID: String) -> Bool {
        guard loans[isbn] == nil else { return false }
        loans[isbn] = memberID
        return true
    }

    /// Returns `isbn`. Currently just frees it unconditionally; does not consult
    /// `reservationQueue`, so a waiting member never automatically receives it back.
    public func returnBook(isbn: String) {
        loans[isbn] = nil
    }

    public func currentHolder(of isbn: String) -> String? {
        loans[isbn]
    }
}

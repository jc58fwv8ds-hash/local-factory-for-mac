/// Looks up books and reports their current status for display.
public final class Catalog {
    private let books: [String: Book]
    private let loanService: LoanService
    private let reservationQueue: ReservationQueue

    public init(books: [Book], loanService: LoanService, reservationQueue: ReservationQueue) {
        self.books = Dictionary(uniqueKeysWithValues: books.map { ($0.isbn, $0) })
        self.loanService = loanService
        self.reservationQueue = reservationQueue
    }

    public func title(for isbn: String) -> String? {
        books[isbn]?.title
    }

    /// Human-readable status. Currently never mentions anyone waiting in `reservationQueue`,
    /// even when someone is.
    public func status(for isbn: String) -> String {
        guard books[isbn] != nil else { return "不明な本です" }
        if let holder = loanService.currentHolder(of: isbn) {
            return "貸出中（\(holder)）"
        }
        return "貸出可能"
    }
}

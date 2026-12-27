/// Reads across the catalog and loan service to describe the whole library's state.
/// Not expected to need editing for the reservation-handoff fix; exists so a correct change
/// must be read and left working, not just the two files that obviously need edits.
public struct LibrarySummary {
    public let totalBooks: Int
    public let onLoanCount: Int
    public let availableCount: Int

    public init(books: [Book], loanService: LoanService) {
        self.totalBooks = books.count
        self.onLoanCount = books.filter { loanService.currentHolder(of: $0.isbn) != nil }.count
        self.availableCount = totalBooks - onLoanCount
    }

    public func describe() -> String {
        "蔵書\(totalBooks)冊中、貸出中\(onLoanCount)冊・貸出可能\(availableCount)冊"
    }
}

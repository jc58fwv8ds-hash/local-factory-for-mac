import Testing
@testable import LibraryLending

struct HoldoutTests {
    @Test func multipleWaitersAreServedInFIFOOrderAcrossTwoReturns() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        queue.reserve(isbn: "1", memberID: "bob")
        queue.reserve(isbn: "1", memberID: "carol")

        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == "bob")

        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == "carol")

        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == nil)
    }

    @Test func theSameMemberReservingTwiceDoesNotDuplicateThemInLine() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        #expect(queue.reserve(isbn: "1", memberID: "bob"))
        #expect(queue.reserve(isbn: "1", memberID: "bob") == false)
        queue.reserve(isbn: "1", memberID: "carol")

        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == "bob")
        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == "carol")
    }

    @Test func returningABookThatIsNotCurrentlyOnLoanDoesNotAssignItToAWaiter() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        // Nobody ever checked "1" out, but someone is waiting for it anyway.
        queue.reserve(isbn: "1", memberID: "bob")
        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == nil)
        // bob is still owed the book if it's ever actually checked out and returned later.
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == "bob")
    }

    @Test func catalogStatusForAnUnknownISBNIsUnaffectedByWaitersOnOtherBooks() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        let catalog = Catalog(
            books: [Book(isbn: "1", title: "銀河鉄道の夜")],
            loanService: loans, reservationQueue: queue
        )
        queue.reserve(isbn: "1", memberID: "bob")
        #expect(catalog.status(for: "999") == "不明な本です")
    }

    @Test func librarySummaryCountsStayCorrectAfterAReservationHandoff() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        let books = [Book(isbn: "1", title: "銀河鉄道の夜"), Book(isbn: "2", title: "注文の多い料理店")]
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        queue.reserve(isbn: "1", memberID: "bob")
        loans.returnBook(isbn: "1")

        let summary = LibrarySummary(books: books, loanService: loans)
        #expect(summary.totalBooks == 2)
        #expect(summary.onLoanCount == 1)
        #expect(summary.availableCount == 1)
    }
}

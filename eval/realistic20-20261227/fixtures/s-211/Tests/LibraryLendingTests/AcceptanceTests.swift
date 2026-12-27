import Testing
@testable import LibraryLending

struct AcceptanceTests {
    @Test func returningABookWithNoWaitersJustFreesIt() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == nil)
    }

    @Test func returningABookWithAWaiterAssignsItToThatWaiterAutomatically() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        queue.reserve(isbn: "1", memberID: "bob")
        loans.returnBook(isbn: "1")
        #expect(loans.currentHolder(of: "1") == "bob")
    }

    @Test func catalogStatusShowsHowManyAreWaitingWhileOnLoan() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        let catalog = Catalog(
            books: [Book(isbn: "1", title: "銀河鉄道の夜")],
            loanService: loans, reservationQueue: queue
        )
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        queue.reserve(isbn: "1", memberID: "bob")
        queue.reserve(isbn: "1", memberID: "carol")
        #expect(catalog.status(for: "1") == "貸出中（alice）・2人待ち")
    }

    @Test func catalogStatusWithNoWaitersOmitsTheWaitingCount() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        let catalog = Catalog(
            books: [Book(isbn: "1", title: "銀河鉄道の夜")],
            loanService: loans, reservationQueue: queue
        )
        #expect(loans.checkOut(isbn: "1", to: "alice"))
        #expect(catalog.status(for: "1") == "貸出中（alice）")
    }

    @Test func catalogStatusForAnAvailableBookIsUnaffectedByWaiters() {
        let queue = ReservationQueue()
        let loans = LoanService(reservationQueue: queue)
        let catalog = Catalog(
            books: [Book(isbn: "1", title: "銀河鉄道の夜")],
            loanService: loans, reservationQueue: queue
        )
        #expect(catalog.status(for: "1") == "貸出可能")
    }
}

import Testing
@testable import CouponBook

struct AcceptanceTests {
    @Test func redeemingTheSameCodeTwiceFailsTheSecondTime() {
        let book = CouponBook()
        book.addCoupon(code: "SAVE10", percentOff: 10)
        #expect(book.redeem(code: "SAVE10"))
        #expect(book.redeem(code: "SAVE10") == false)
    }

    @Test func addingACouponWithOutOfRangePercentIsRejected() {
        let book = CouponBook()
        #expect(book.addCoupon(code: "BAD", percentOff: 0) == false)
        #expect(book.addCoupon(code: "BAD", percentOff: 101) == false)
    }

    @Test func redeemingAnUnknownCodeFails() {
        let book = CouponBook()
        #expect(book.redeem(code: "NOPE") == false)
    }
}

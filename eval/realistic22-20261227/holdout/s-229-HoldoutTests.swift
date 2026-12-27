import Testing
@testable import CouponBook

struct HoldoutTests {
    @Test func activeCouponsExcludesRedeemedOnes() {
        let book = CouponBook()
        book.addCoupon(code: "A", percentOff: 10)
        book.addCoupon(code: "B", percentOff: 20)
        book.redeem(code: "A")
        #expect(book.activeCoupons() == ["B"])
    }

    @Test func activeCouponsIsEmptyWhenNoneHaveBeenAdded() {
        #expect(CouponBook().activeCoupons().isEmpty)
    }

    @Test func activeCouponsIncludesEverythingWhenNothingIsRedeemedYet() {
        let book = CouponBook()
        book.addCoupon(code: "A", percentOff: 10)
        book.addCoupon(code: "B", percentOff: 20)
        #expect(Set(book.activeCoupons()) == ["A", "B"])
    }

    @Test func aRejectedDoubleRedeemDoesNotRemoveTheCodeFromActiveCoupons() {
        let book = CouponBook()
        book.addCoupon(code: "A", percentOff: 10)
        book.redeem(code: "A")
        _ = book.redeem(code: "A")
        #expect(book.activeCoupons().isEmpty)
        #expect(book.isRedeemed("A"))
    }
}

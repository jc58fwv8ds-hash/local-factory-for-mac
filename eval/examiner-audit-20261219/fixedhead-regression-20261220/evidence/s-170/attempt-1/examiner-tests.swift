import Foundation
import Testing
@testable import CouponKit

@Test func examiner_TruncationAndCapBoundaryFromRequest() throws {
    applyCoupon(total: 10000, couponPercent: 20, cap: 1999)
    applyCoupon(total: 10000, couponPercent: 20, cap: 2000)
    applyCoupon(total: 10000, couponPercent: 20, cap: 2001)
    let observed = try (applyCoupon(total: 10000, couponPercent: 20, cap: 1999))
    #expect(observed == 8001)
}

@Test func examiner_TruncationAndCapBoundaryFromRequest2() throws {
    applyCoupon(total: 10000, couponPercent: 20, cap: 1999)
    applyCoupon(total: 10000, couponPercent: 20, cap: 2000)
    applyCoupon(total: 10000, couponPercent: 20, cap: 2001)
    let observed = try (applyCoupon(total: 10000, couponPercent: 20, cap: 2000))
    #expect(observed == 8000)
}

@Test func examiner_TruncationAndCapBoundaryFromRequest3() throws {
    applyCoupon(total: 10000, couponPercent: 20, cap: 1999)
    applyCoupon(total: 10000, couponPercent: 20, cap: 2000)
    applyCoupon(total: 10000, couponPercent: 20, cap: 2001)
    let observed = try (applyCoupon(total: 10000, couponPercent: 20, cap: 2001))
    #expect(observed == 8000)
}

@Test func examiner_CouponPercentClampedToHundred() throws {
    applyCoupon(total: 1000, couponPercent: 150, cap: 10000)
    applyCoupon(total: 1000, couponPercent: 100, cap: 10000)
    let observed = try (applyCoupon(total: 1000, couponPercent: 150, cap: 10000))
    #expect(observed == 0)
}

@Test func examiner_NegativeTotalReturnsZero() throws {
    let observed = try (applyCoupon(total: -500, couponPercent: 20, cap: 100))
    #expect(observed == 0)
}

@Test func examiner_NegativeTaxTreatedAsZero() throws {
    let observed = try (finalTotal(total: 8500, couponPercent: 0, cap: 0, taxPercent: -5))
    #expect(observed == 8500)
}

@Test func examiner_FinalTotalWithNoCouponAndTax() throws {
    let observed = try (finalTotal(total: 10000, couponPercent: 0, cap: 1500, taxPercent: 0))
    #expect(observed == 10000)
}

@Test func examiner_FinalTotalRequestExample() throws {
    let observed = try (finalTotal(total: 10000, couponPercent: 20, cap: 1500, taxPercent: 10))
    #expect(observed == 9350)
}



@Test func examiner_counterexampleCapBoundaries() throws {
    let result1 = applyCoupon(total: 10000, couponPercent: 20, cap: 1999)
    let result2 = applyCoupon(total: 10000, couponPercent: 20, cap: 2000)
    let result3 = applyCoupon(total: 10000, couponPercent: 20, cap: 2001)
    let observed = try ([result1, result2, result3])
    #expect(observed == [8001, 8000, 8000])
}

@Test func examiner_counterexampleClampedPercent() throws {
    let result = applyCoupon(total: 1000, couponPercent: 150, cap: 10000)
    let observed = try (result)
    #expect(observed == 0)
}


@Test func examiner_counterexampleCouponZeroAndHundredPercent() throws {
    let r1 = applyCoupon(total: 10000, couponPercent: 0, cap: 1500)
    let r2 = applyCoupon(total: 10000, couponPercent: 100, cap: 1500)
    let observed = try ([r1, r2])
    #expect(observed == [10000, 8500])
}


@Test func examiner_counterexampleFinalTotalWithCap() throws {
    let result = finalTotal(total: 10000, couponPercent: 20, cap: 1500, taxPercent: 10)
    let observed = try (result)
    #expect(observed == 9350)
}

@Test func examiner_counterexampleNegativeTotal() throws {
    let result = applyCoupon(total: -500, couponPercent: 20, cap: 100)
    let observed = try (result)
    #expect(observed == 0)
}

@Test func examiner_counterexampleTaxPercentBoundaries() throws {
    let r1 = finalTotal(total: 8500, couponPercent: 0, cap: 0, taxPercent: -5)
    let r2 = finalTotal(total: 8500, couponPercent: 0, cap: 0, taxPercent: 0)
    let r3 = finalTotal(total: 8500, couponPercent: 0, cap: 0, taxPercent: 100)
    let observed = try ([r1, r2, r3])
    #expect(observed == [8500, 8500, 17000])
}

@Test func examiner_counterexampleTaxTruncation() throws {
    let result = finalTotal(total: 999, couponPercent: 0, cap: 0, taxPercent: 3)
    let observed = try (result)
    #expect(observed == 1028)
}

@Test func examiner_counterexampleTruncation() throws {
    let result = applyCoupon(total: 1005, couponPercent: 3, cap: 1000)
    let observed = try (result)
    #expect(observed == 975)
}

@Test func examiner_counterexampleZeroTotalCoupon() throws {
    let result = applyCoupon(total: 0, couponPercent: 100, cap: 1500)
    let observed = try (result)
    #expect(observed == 0)
}

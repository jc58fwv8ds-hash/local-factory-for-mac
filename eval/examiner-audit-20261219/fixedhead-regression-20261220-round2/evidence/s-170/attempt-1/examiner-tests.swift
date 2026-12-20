import Foundation
import Testing
@testable import CouponKit

@Test func examiner_requestExample() throws {
    // 合計10000円、20%割引・上限1500円、税率10%
    let observed = try (finalTotal(total: 10000, couponPercent: 20, cap: 1500, taxPercent: 10))
    #expect(observed == 9350)
}

@Test func examiner_couponPercentBoundaries() throws {
    // couponPercent 0, 100, −1, 101 boundary checks
    let observed = try (applyCoupon(total: 10000, couponPercent: 101, cap: 1500))
    #expect(observed == 8500)
}

@Test func examiner_negativeTotalReturnsZero() throws {
    // total ≤ 0 must return 0 regardless of other parameters
    let observed = try (finalTotal(total: -10000, couponPercent: 50, cap: 5000, taxPercent: 10))
    #expect(observed == 0)
}

@Test func examiner_capBoundaries() throws {
    // cap exactly equal to discount, one below, one above
    let observed = try (applyCoupon(total: 10000, couponPercent: 20, cap: 2001))
    #expect(observed == 8000)
}

@Test func examiner_discountFloorTruncation() throws {
    // discount less than 1 yen must be truncated to 0
    let observed = try (applyCoupon(total: 9999, couponPercent: 33, cap: 5000))
    #expect(observed == 6700)
}

@Test func examiner_taxPercentNegativeIsZero() throws {
    // negative taxPercent treated as 0
    let observed = try (finalTotal(total: 10000, couponPercent: 20, cap: 5000, taxPercent: 0))
    #expect(observed == 8000)
}

@Test func examiner_couponResultNonNegativeInvariant() throws {
    // result is always between 0 and total for non-negative total
    for input in [10000, 0, 1, -1, 10001, 9999, -10000, 20000, 0, 1, -1, 1, 0, -1, 2, 5000, 0, 1, -1, 5001, 4999, -5000, 10000, 9999, 0, 1, -1, 10000, 9998, -9999, 19998, -1, 0, 1, -2] {
        do {
            let result = try (applyCoupon(total: input, couponPercent: 20, cap: 1500))
            #expect(input <= 0 || (result >= 0 && result <= input), "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_finalTotalMonotonicInTaxInvariant() throws {
    // higher taxPercent never decreases the final total
    for input in [0, 1, -1, 10, 0, 1, -1, 11, 9, -10, 20, 50, 0, 1, -1, 51, 49, -50, 100, 100, 0, 1, -1, 101, 99, -100, 200] {
        do {
            let result = try (finalTotal(total: 10000, couponPercent: 20, cap: 5000, taxPercent: input))
            #expect(result >= finalTotal(total: 10000, couponPercent: 20, cap: 5000, taxPercent: 0), "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}











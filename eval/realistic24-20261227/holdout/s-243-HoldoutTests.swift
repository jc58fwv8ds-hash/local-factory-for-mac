import Testing
@testable import PriceRounder

struct HoldoutTests {
    // 2.5 and 4.5 are the exact-midpoint ambiguous cases. Either "round half up"
    // (2.5->3, 4.5->5) or "round half to even" (2.5->2, 4.5->4) is accepted, but
    // the two midpoint cases must follow the SAME rule (no mixing).
    @Test func exactMidpointCasesFollowOneConsistentRule() {
        let r1 = PriceRounder.toCents(2.5)
        let r2 = PriceRounder.toCents(4.5)
        let halfUp = (r1 == 3 && r2 == 5)
        let halfEven = (r1 == 2 && r2 == 4)
        #expect(halfUp || halfEven)
    }

    @Test func truncationIsNeverUsedEvenAtTheMidpoint() {
        // Truncating 2.5 would give 2, which happens to coincide with half-even,
        // but truncating 6.5 gives 6 under truncation and also 6 under half-even
        // (6 is even) -- so disambiguate with 5.5, where truncation gives 5 but
        // both legitimate rules give 6.
        #expect(PriceRounder.toCents(5.5) == 6)
    }

    @Test func nonMidpointRoundingStillWorksNearTheMidpointCases() {
        #expect(PriceRounder.toCents(2.4) == 2)
        #expect(PriceRounder.toCents(2.6) == 3)
    }
}

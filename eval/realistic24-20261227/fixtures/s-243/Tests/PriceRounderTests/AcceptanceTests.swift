import Testing
@testable import PriceRounder

struct AcceptanceTests {
    @Test func anAmountClearlyBelowTheMidpointRoundsDown() {
        #expect(PriceRounder.toCents(3.3) == 3)
    }

    @Test func anAmountClearlyAboveTheMidpointRoundsUp() {
        #expect(PriceRounder.toCents(3.7) == 4)
    }

    @Test func anotherAmountClearlyAboveTheMidpointRoundsUp() {
        #expect(PriceRounder.toCents(3.8) == 4)
    }
}

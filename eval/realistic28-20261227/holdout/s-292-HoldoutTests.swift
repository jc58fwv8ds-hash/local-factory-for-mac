import Testing
@testable import RestaurantReservation

struct HoldoutTests {
    @Test func aLargePartyWithADepositIsConfirmedIfWithinCapacity() {
        let party = Party(id: "P1", size: 8, hasDepositPaid: true)
        let restaurant = Restaurant(id: "R1", maxPartySize: 20)
        #expect(ReservationService.reserve(party: party, restaurant: restaurant) == .confirmed)
    }

    @Test func requiresDepositIsFalseForPartiesUnderEight() {
        #expect(PartySizeClassifier.requiresDeposit(for: Party(id: "P2", size: 7, hasDepositPaid: false)) == false)
    }

    @Test func reservationValidatorRejectsLargePartiesWithoutADepositDirectly() {
        let party = Party(id: "P1", size: 8, hasDepositPaid: false)
        let restaurant = Restaurant(id: "R1", maxPartySize: 20)
        #expect(ReservationValidator.validate(party: party, restaurant: restaurant)
            == .rejected(reason: "デポジットが必要です"))
    }

    @Test func aSmallPartyExceedingRestaurantCapacityIsStillDeclinedForSize() {
        // size 6 is under the deposit threshold (8), so the deposit rule never applies here --
        // this isolates the plain capacity rejection from the deposit rejection.
        let party = Party(id: "P3", size: 6, hasDepositPaid: false)
        let restaurant = Restaurant(id: "R1", maxPartySize: 4)
        #expect(ReservationService.reserve(party: party, restaurant: restaurant)
            == .declined(reason: "人数が多すぎます"))
    }

    @Test func reservationSummaryConfirmedCountReflectsDeclinesCorrectly() {
        let largeNoDeposit = Party(id: "P1", size: 8, hasDepositPaid: false)
        let small = Party(id: "P2", size: 2, hasDepositPaid: false)
        let restaurant = Restaurant(id: "R1", maxPartySize: 20)
        let results = [
            ReservationService.reserve(party: largeNoDeposit, restaurant: restaurant),
            ReservationService.reserve(party: small, restaurant: restaurant),
        ]
        #expect(ReservationSummary.confirmedCount(results) == 1)
    }
}

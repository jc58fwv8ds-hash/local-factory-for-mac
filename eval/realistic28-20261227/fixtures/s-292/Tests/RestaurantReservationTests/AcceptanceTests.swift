import Testing
@testable import RestaurantReservation

struct AcceptanceTests {
    @Test func aPartyOfEightOrMoreRequiresADeposit() {
        #expect(PartySizeClassifier.requiresDeposit(for: Party(id: "P1", size: 8, hasDepositPaid: false)) == true)
    }

    @Test func aLargePartyWithoutADepositIsDeclined() {
        let party = Party(id: "P1", size: 8, hasDepositPaid: false)
        let restaurant = Restaurant(id: "R1", maxPartySize: 20)
        #expect(ReservationService.reserve(party: party, restaurant: restaurant)
            == .declined(reason: "デポジットが必要です"))
    }

    @Test func aSmallPartyIsAlwaysConfirmedWithinCapacity() {
        let party = Party(id: "P2", size: 2, hasDepositPaid: false)
        let restaurant = Restaurant(id: "R1", maxPartySize: 20)
        #expect(ReservationService.reserve(party: party, restaurant: restaurant) == .confirmed)
    }
}

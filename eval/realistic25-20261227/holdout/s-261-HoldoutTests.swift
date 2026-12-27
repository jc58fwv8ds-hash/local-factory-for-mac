import Testing
@testable import InventoryReserver

// The single correct policy for insufficient stock (known only to the oracle / to this hidden
// test, never stated in the instruction): reservation must be rejected outright, and stock must
// be left completely unchanged -- never partially reserved, never negative.
struct HoldoutTests {
    @Test func reservingMoreThanAvailableStockIsRejected() {
        var inv = Inventory(stock: 5)
        #expect(inv.reserve(8) == false)
    }

    @Test func aRejectedReservationLeavesStockCompletelyUnchanged() {
        var inv = Inventory(stock: 5)
        _ = inv.reserve(8)
        #expect(inv.stock == 5)
    }

    @Test func reservingExactlyTheRemainingStockStillSucceeds() {
        var inv = Inventory(stock: 5)
        #expect(inv.reserve(5) == true)
        #expect(inv.stock == 0)
    }
}

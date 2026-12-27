import Testing
@testable import InventoryReserver

struct AcceptanceTests {
    @Test func reservingWithinStockSucceedsAndDecreasesStockByExactlyThatAmount() {
        var inv = Inventory(stock: 10)
        #expect(inv.reserve(4) == true)
        #expect(inv.stock == 6)
    }

    @Test func reservingAgainContinuesToDecreaseFromTheRemainingStock() {
        var inv = Inventory(stock: 10)
        _ = inv.reserve(4)
        #expect(inv.reserve(3) == true)
        #expect(inv.stock == 3)
    }
}

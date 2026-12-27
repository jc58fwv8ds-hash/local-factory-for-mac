import Testing
@testable import Cart

struct AcceptanceTests {
    @Test func removingOneUnitLeavesTheRestInPlace() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 3, unitPriceCents: 100)
        cart.removeOne(named: "apple")
        #expect(cart.items.first(where: { $0.name == "apple" })?.quantity == 2)
    }

    @Test func addingWithZeroQuantityIsRejected() {
        let cart = Cart()
        #expect(cart.add(name: "apple", quantity: 0, unitPriceCents: 100) == false)
        #expect(cart.items.isEmpty)
    }

    @Test func applyingAValidDiscountReducesTheTotal() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 2, unitPriceCents: 100)
        #expect(cart.applyDiscount(percent: 10))
        #expect(cart.totalCents() == 180)
    }

    @Test func applyingAnOutOfRangeDiscountIsRejected() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 1, unitPriceCents: 100)
        #expect(cart.applyDiscount(percent: 101) == false)
        #expect(cart.totalCents() == 100)
    }
}

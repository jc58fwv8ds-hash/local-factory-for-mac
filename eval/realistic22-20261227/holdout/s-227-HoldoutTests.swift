import Testing
@testable import Cart

struct HoldoutTests {
    @Test func removingTheLastUnitDeletesTheEntryEntirely() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 1, unitPriceCents: 100)
        #expect(cart.removeOne(named: "apple"))
        #expect(cart.items.isEmpty)
    }

    @Test func currentDiscountPercentDefaultsToZero() {
        let cart = Cart()
        #expect(cart.currentDiscountPercent() == 0)
    }

    @Test func currentDiscountPercentReflectsTheLastAppliedValue() {
        let cart = Cart()
        #expect(cart.applyDiscount(percent: 25))
        #expect(cart.currentDiscountPercent() == 25)
    }

    @Test func reapplyingADiscountOverwritesRatherThanStacking() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 1, unitPriceCents: 1000)
        #expect(cart.applyDiscount(percent: 10))
        #expect(cart.applyDiscount(percent: 50))
        #expect(cart.totalCents() == 500)
        #expect(cart.currentDiscountPercent() == 50)
    }

    @Test func aNegativeDiscountIsRejectedAndLeavesThePreviousValueInPlace() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 1, unitPriceCents: 100)
        #expect(cart.applyDiscount(percent: 20))
        #expect(cart.applyDiscount(percent: -5) == false)
        #expect(cart.currentDiscountPercent() == 20)
        #expect(cart.totalCents() == 80)
    }

    @Test func aFullHundredPercentDiscountMakesTheTotalZero() {
        let cart = Cart()
        cart.add(name: "apple", quantity: 3, unitPriceCents: 100)
        #expect(cart.applyDiscount(percent: 100))
        #expect(cart.totalCents() == 0)
    }
}

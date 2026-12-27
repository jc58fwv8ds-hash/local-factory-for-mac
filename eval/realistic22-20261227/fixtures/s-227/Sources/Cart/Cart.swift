/// A shopping cart. Amounts are in integer cents (no floating point).
public final class Cart {
    public private(set) var items: [CartItem] = []

    public init() {}

    @discardableResult
    public func add(name: String, quantity: Int, unitPriceCents: Int) -> Bool {
        guard quantity > 0, unitPriceCents >= 0 else { return false }
        items.append(CartItem(name: name, quantity: quantity, unitPriceCents: unitPriceCents))
        return true
    }

    @discardableResult
    public func removeOne(named name: String) -> Bool {
        guard let index = items.firstIndex(where: { $0.name == name }) else { return false }
        items[index].quantity -= 1
        if items[index].quantity <= 0 { items.remove(at: index) }
        return true
    }

    public func totalCents() -> Int {
        items.reduce(0) { $0 + $1.quantity * $1.unitPriceCents }
    }

    public func mostExpensiveItem() -> CartItem? {
        items.max(by: { $0.unitPriceCents < $1.unitPriceCents })
    }

    // Discount support does not exist yet: no stored percent, no applyDiscount, no
    // currentDiscountPercent, and totalCents() above never applies one.
}

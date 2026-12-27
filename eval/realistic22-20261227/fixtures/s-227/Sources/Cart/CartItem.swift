public struct CartItem: Equatable {
    public let name: String
    public var quantity: Int
    public let unitPriceCents: Int

    public init(name: String, quantity: Int, unitPriceCents: Int) {
        self.name = name
        self.quantity = quantity
        self.unitPriceCents = unitPriceCents
    }
}

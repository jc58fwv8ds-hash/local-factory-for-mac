public struct Inventory: Sendable {
    public private(set) var stock: Int
    public init(stock: Int) { self.stock = stock }

    /// `stock` represents physical units currently on the shelf.
    // BUG: never actually checks or adjusts stock at all.
    public mutating func reserve(_ amount: Int) -> Bool {
        true
    }
}

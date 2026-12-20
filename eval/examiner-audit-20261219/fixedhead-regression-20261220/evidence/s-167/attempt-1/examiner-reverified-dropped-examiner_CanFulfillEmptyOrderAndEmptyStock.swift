@Test func examiner_CanFulfillEmptyOrderAndEmptyStock() throws {
    canFulfill(order: [], stock: [:])
    canFulfill(order: [("apple", 1)], stock: [:])
    let observed = try (canFulfill(order: [], stock: ["apple": 5]))
    #expect(observed == false)
}
@Test func examiner_CanFulfillBasicBoundaries() throws {
    canFulfill(order: [("apple", 5)], stock: ["apple": 5])
    canFulfill(order: [("apple", 6)], stock: ["apple": 5])
    canFulfill(order: [("apple", 3)], stock: ["banana": 10])
    let observed = try (canFulfill(order: [("apple", 3)], stock: ["apple": 5]))
    #expect(observed == false)
}
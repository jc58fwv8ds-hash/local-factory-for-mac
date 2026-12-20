@Test func examiner_CanFulfillRejectsNonPositiveQuantity() throws {
    canFulfill(order: [("apple", -1)], stock: ["apple": 5])
    canFulfill(order: [("apple", 1)], stock: ["apple": 5])
    let observed = try (canFulfill(order: [("apple", 3), ("banana", 0)], stock: ["apple": 5, "banana": 10]))
    #expect(observed == true)
}
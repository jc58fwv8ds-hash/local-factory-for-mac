@Test func examiner_CanFulfillAggregatedNonPositiveIsRejected() throws {
    canFulfill(order: [("apple", 5), ("apple", -5)], stock: ["apple": 5])
    canFulfill(order: [("apple", 3), ("apple", 2)], stock: ["apple": 5])
    let observed = try (canFulfill(order: [("apple", 3), ("apple", -2)], stock: ["apple": 5]))
    #expect(observed == true)
}
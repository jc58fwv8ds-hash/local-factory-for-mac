@Test func examiner_canFulfillZeroQuantityAggregatedWithPositiveStillFalse() throws {
    let observed = try (canFulfill(order: [("apple", 3), ("apple", 0)], stock: ["apple": 3]))
    #expect(observed == true)
}
@Test func examiner_counterexampleRemainderDistributedLeftToRight() throws {
    let result = justify(["a", "b", "c", "d"], width: 8)
    let observed = try (result)
    #expect(observed == ["a  b c d"])
}
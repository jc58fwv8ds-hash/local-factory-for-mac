@Test func examiner_singleWordLinePaddedToWidth() throws {
    let result = justify(["a", "b", "c", "d", "e"], width: 5)
    let observed = try (result.first!)
    #expect(observed == "a    ")
}
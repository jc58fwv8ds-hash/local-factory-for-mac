@Test func examiner_counterexampleExtraSpacesDistributedLeftToRight() throws {
    let result = justify(["a","b","c","d","e"], width: 9)
    let observed = try (result.first)
    #expect(observed == "a  b  c  e")
}
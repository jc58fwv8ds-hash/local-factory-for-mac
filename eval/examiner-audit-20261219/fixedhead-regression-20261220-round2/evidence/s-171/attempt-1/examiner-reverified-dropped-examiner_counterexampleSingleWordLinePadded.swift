@Test func examiner_counterexampleSingleWordLinePadded() throws {
    let result = justify(["aa","b","c","d","e"], width: 8)
    let observed = try (result.first)
    #expect(observed == "aa      ")
}
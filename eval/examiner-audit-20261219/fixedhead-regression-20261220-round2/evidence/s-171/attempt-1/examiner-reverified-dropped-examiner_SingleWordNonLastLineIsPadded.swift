@Test func examiner_SingleWordNonLastLineIsPadded() throws {
    let words = ["aa", "b"]
    let observed = try (justify(words, width: 5))
    #expect(observed == ["aa   ", "b"])
}
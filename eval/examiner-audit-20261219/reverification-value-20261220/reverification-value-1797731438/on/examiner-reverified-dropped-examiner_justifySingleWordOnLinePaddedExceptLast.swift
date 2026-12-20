@Test func examiner_justifySingleWordOnLinePaddedExceptLast() throws {
    let result = justify(["aa", "bb", "cc", "dd"], width: 5)
    let observed = try (result)
    #expect(observed == ["aa   ", "bb   ", "cc   ", "dd"])
}
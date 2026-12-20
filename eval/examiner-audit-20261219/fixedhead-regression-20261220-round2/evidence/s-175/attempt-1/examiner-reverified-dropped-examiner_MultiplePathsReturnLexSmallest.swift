@Test func examiner_MultiplePathsReturnLexSmallest() throws {
    let input = ["S..", "...", "..G"]
    let observed = try (mazePath(input))
    #expect(observed == "DRDR")
}
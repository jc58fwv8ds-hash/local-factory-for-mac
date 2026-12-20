@Test func examiner_mazeMultipleShortestPathsLexOrder() throws {
    let input = ["S.G", "..."]
    let observed = try (mazePath(input))
    #expect(observed == "DD")
}
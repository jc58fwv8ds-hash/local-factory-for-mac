@Test func examiner_mazeDetourThroughOpenBottom() throws {
    let input = ["S#G", "..."]
    let observed = try (mazePath(input))
    #expect(observed == "DRU")
}
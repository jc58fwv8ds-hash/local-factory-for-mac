@Test func examiner_counterexampleAlphabeticalBFSOrder() throws {
    let grid = ["S#G", "..."]
    let observed = try (mazePath(grid))
    #expect(observed == "RDR")
}
@Test func examiner_ThreeByThreeLexicographicShortest() throws {
    let grid = ["S..", "...", "..G"]
    let observed = try (mazePath(grid))
    #expect(observed == "DRR")
}
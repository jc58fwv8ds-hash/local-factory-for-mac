@Test func examiner_pathWithWallBypass2() throws {
    let grid = ["S..", "...", "..G"]
    let observed = try (mazePath(grid))
    #expect(observed == "DRR")
}
@Test func examiner_mazeDetourAroundWall() throws {
    let input = ["S#.", "...", ".#G"]
    let observed = try (mazePath(input))
    #expect(observed == "RRDD")
}
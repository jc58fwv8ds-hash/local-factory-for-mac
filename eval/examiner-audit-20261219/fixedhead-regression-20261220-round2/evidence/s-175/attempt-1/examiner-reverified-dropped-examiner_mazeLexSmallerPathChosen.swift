@Test func examiner_mazeLexSmallerPathChosen() throws {
    let input = ["S..", "...", "..G"]
    let observed = try (mazePath(input))
    #expect(observed == "DRDR")
}
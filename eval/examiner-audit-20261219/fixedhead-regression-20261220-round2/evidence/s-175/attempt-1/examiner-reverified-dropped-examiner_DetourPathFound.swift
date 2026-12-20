@Test func examiner_DetourPathFound() throws {
    let input = ["S#G", "..."]
    let observed = try (mazePath(input))
    #expect(observed == "RDR")
}
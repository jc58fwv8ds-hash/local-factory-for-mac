@Test func examiner_WallSurroundedGoalReturnsNil() throws {
    let grid = ["S.", "#G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}
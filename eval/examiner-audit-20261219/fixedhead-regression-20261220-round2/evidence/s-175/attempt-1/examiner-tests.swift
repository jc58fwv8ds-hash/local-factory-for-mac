import Foundation
import Testing
@testable import MazeKit



@Test func examiner_UnreachableByWallReturnsNil() throws {
    let input = ["S#G", "#.#"]
    let observed = try (mazePath(input))
    #expect(observed == nil)
}

@Test func examiner_TwoStartsReturnsNil() throws {
    let input = ["S.", ".G", "S."]
    let observed = try (mazePath(input))
    #expect(observed == nil)
}

@Test func examiner_TwoGoalsReturnsNil() throws {
    let input = ["S.", ".G", ".G"]
    let observed = try (mazePath(input))
    #expect(observed == nil)
}

@Test func examiner_NoStartNoGoalReturnsNil() throws {
    let input = [".", "."]
    let observed = try (mazePath(input))
    #expect(observed == nil)
}

@Test func examiner_EmptyGridReturnsNil() throws {
    let observed = try (mazePath([]))
    #expect(observed == nil)
}




@Test func examiner_mazeEmptyGridReturnsNil() throws {
    let input: [String] = []
    let observed = try (mazePath(input))
    #expect(observed == nil)
}

@Test func examiner_mazeJaggedRowsReturnsNil() throws {
    let input = ["S..", ".G"]
    let observed = try (mazePath(input))
    #expect(observed == nil)
}




@Test func examiner_mazeTwoByTwoLexicographic() throws {
    let input = ["S.", ".G"]
    let observed = try (mazePath(input))
    #expect(observed == "DR")
}


@Test func examiner_counterexampleEmptyGrid() throws {
    let observed = try (mazePath([]))
    #expect(observed == nil)
}

@Test func examiner_counterexampleTwoSAndTwoG() throws {
    let grid = ["S", "G", "S", "G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

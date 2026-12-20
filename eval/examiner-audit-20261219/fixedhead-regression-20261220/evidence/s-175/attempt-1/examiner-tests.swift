import Foundation
import Testing
@testable import MazeKit

@Test func examiner_EmptyGridReturnsNil() throws {
    let grid: [String] = []
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_MultipleStartsReturnNil() throws {
    let grid = ["S.", ".GS"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_MultipleGoalsReturnNil() throws {
    let grid = ["SG", "GS"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_MismatchedRowLengthsReturnNil() throws {
    let grid = ["S.", "..G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_UnreachableGoalReturnsNil() throws {
    let grid = ["S#G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_PathWithPassageReturnsRR() throws {
    let grid = ["S.G"]
    let observed = try (mazePath(grid))
    #expect(observed == "RR")
}




@Test func examiner_NoStartOrGoalReturnsNil() throws {
    let grid = [".", "."]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_PathWithInteriorWallReturnsCorrectDirection() throws {
    let grid = ["S.#", "...", ".G."]
    let observed = try (mazePath(grid))
    #expect(observed == "DRR")
}

@Test func examiner_PathWithOpenCellReturnsCorrectDirection() throws {
    let grid = ["S.G"]
    let observed = try (mazePath(grid))
    #expect(observed == "RR")
}



@Test func examiner_SingleColumnVerticalPath() throws {
    let grid = ["S", ".", "G"]
    let observed = try (mazePath(grid))
    #expect(observed == "DD")
}


@Test func examiner_TwoByTwoPathIsDR() throws {
    let grid = ["S.", ".G"]
    let observed = try (mazePath(grid))
    #expect(observed == "DR")
}


@Test func examiner_counterexampleDROrder() throws {
    let grid = ["S.", ".G"]
    let observed = try (mazePath(grid))
    #expect(observed == "DR")
}

@Test func examiner_counterexampleEmptyGrid() throws {
    let grid: [String] = []
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_counterexampleMismatchedLengthsReachable() throws {
    let grid = ["S.", "..G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_lengthCheckAllEqual() throws {
    let grid = ["S.", "..G"]
    let observed = try (grid.allSatisfy { $0.count == grid[0].count })
    #expect(observed == false)
}

@Test func examiner_lengthCheckAllEqual2() throws {
    let grid = ["S.", ".G"]
    let observed = try (grid.allSatisfy { $0.count == grid[0].count })
    #expect(observed == true)
}

@Test func examiner_noG() throws {
    let grid = ["S.", "S."]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_noS() throws {
    let grid = [".", ".G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}



@Test func examiner_pathWithWallBypass3() throws {
    let grid = ["S.G"]
    let observed = try (mazePath(grid))
    #expect(observed == "RR")
}

@Test func examiner_singleRowVertical() throws {
    let grid = ["S", "G"]
    let observed = try (mazePath(grid))
    #expect(observed == "D")
}

@Test func examiner_skipWalls() throws {
    let grid = ["S#G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_twoG() throws {
    let grid = ["S.", "GG"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_twoS() throws {
    let grid = ["SS", ".G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

@Test func examiner_unreachable() throws {
    let grid = ["S.", "#G"]
    let observed = try (mazePath(grid))
    #expect(observed == nil)
}

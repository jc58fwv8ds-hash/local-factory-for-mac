import Foundation
import Testing
@testable import PathKit

@Test func examiner_shortestPathOverLongerPath() throws {
    let edges: [(String, String)] = [("A","B"), ("B","C"), ("C","D"), ("A","D")]
    let observed = try (findPath(edges: edges, from: "A", to: "D"))
    #expect(observed == ["A", "D"])
}

@Test func examiner_reversedEdgePath() throws {
    let edges: [(String, String)] = [("B","A"), ("A","C")]
    let observed = try (findPath(edges: edges, from: "A", to: "C"))
    #expect(observed == ["A", "C"])
}

@Test func examiner_lexicographicTieBreaking() throws {
    let edges: [(String, String)] = [("A","D"), ("A","B"), ("B","E"), ("D","E")]
    let observed = try (findPath(edges: edges, from: "A", to: "E"))
    #expect(observed == ["A", "B", "E"])
}

@Test func examiner_unreachableNodeReturnsNil() throws {
    let edges: [(String, String)] = [("A","B")]
    let observed = try (findPath(edges: edges, from: "A", to: "C"))
    #expect(observed == nil)
}

@Test func examiner_emptyEdgesDifferentNodesReturnsNil() throws {
    let observed = try (findPath(edges: [], from: "A", to: "B"))
    #expect(observed == nil)
}

@Test func examiner_pathStartsAtFrom() throws {
    let edges: [(String, String)] = [("A","B"), ("B","C"), ("C","D")]
    let observed = try (findPath(edges: edges, from: "A", to: "D")!.first)
    #expect(observed == "A")
}

@Test func examiner_pathEndsAtTo() throws {
    let edges: [(String, String)] = [("A","B"), ("B","C"), ("C","D")]
    let observed = try (findPath(edges: edges, from: "A", to: "D")!.last)
    #expect(observed == "D")
}


@Test func examiner_pathIsReproducibleFromResult() throws {
    let edges: [(String, String)] = [("A","B"), ("B","C"), ("C","D"), ("D","E")]
    for input in [findPath(edges: [("A","B"), ("B","C"), ("C","D"), ("D","E")], from: "A", to: "E")!, findPath(edges: [("A","B"), ("B","C"), ("A","D"), ("D","C")], from: "A", to: "C")!, findPath(edges: [("A","B"), ("B","C")], from: "A", to: "C")!, findPath(edges: [("A","B"), ("B","A")], from: "A", to: "A")!, findPath(edges: [("A","B"), ("B","C"), ("C","D")], from: "A", to: "D")!] {
        do {
            let result = try (findPath(edges: edges, from: "A", to: "E"))
            #expect(findPath(edges: edges, from: result!.first!, to: result!.last!) == result, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}




@Test func examiner_emptyEdgesUnreachable() throws {
    let observed = try (findPath(edges: [], from: "A", to: "B"))
    #expect(observed == nil)
}




@Test func examiner_selfTargetWithEdgesPresent() throws {
    let observed = try (findPath(edges: [("A", "B")], from: "A", to: "A"))
    #expect(observed == ["A"])
}



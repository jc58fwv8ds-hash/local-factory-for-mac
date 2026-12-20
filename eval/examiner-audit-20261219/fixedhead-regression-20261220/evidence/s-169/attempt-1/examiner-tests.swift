import Foundation
import Testing
@testable import PathKit

@Test func examiner_singleEdgeForward() throws {
    let edges: [(String, String)] = [("A", "B")]
    let observed = try (findPath(edges: edges, from: "A", to: "B"))
    #expect(observed == ["A", "B"])
}

@Test func examiner_singleEdgeReverse() throws {
    let edges: [(String, String)] = [("B", "A")]
    let observed = try (findPath(edges: edges, from: "A", to: "B"))
    #expect(observed == ["A", "B"])
}

@Test func examiner_unreachableNil() throws {
    let edges: [(String, String)] = [("A", "B")]
    let observed = try (findPath(edges: edges, from: "A", to: "C"))
    #expect(observed == nil)
}

@Test func examiner_sameNodeWithEdges() throws {
    let edges: [(String, String)] = [("A", "B")]
    let observed = try (findPath(edges: edges, from: "A", to: "A"))
    #expect(observed == ["A"])
}

@Test func examiner_sameNodeOther() throws {
    let edges: [(String, String)] = [("A", "B")]
    let observed = try (findPath(edges: edges, from: "B", to: "B"))
    #expect(observed == ["B"])
}

@Test func examiner_lexSmallerAmongEqualPaths() throws {
    let edges: [(String, String)] = [("A", "B"), ("A", "C"), ("B", "D"), ("C", "D")]
    let observed = try (findPath(edges: edges, from: "A", to: "D"))
    #expect(observed == ["A", "B", "D"])
}


@Test func examiner_counterexampleNeighborLexOrder() throws {
    let edges: [(String, String)] = [("A","B"),("B","C"),("A","D"),("D","C")]
    let observed = try (findPath(edges: edges, from: "A", to: "C"))
    #expect(observed == ["A","B","C"])
}

@Test func examiner_counterexampleSameNodeWithCycle() throws {
    let edges: [(String, String)] = [("A","B"),("B","C"),("C","A")]
    let observed = try (findPath(edges: edges, from: "A", to: "A"))
    #expect(observed == ["A"])
}

@Test func examiner_counterexampleUndirectedReverse() throws {
    let edges: [(String, String)] = [("B","A"),("C","B")]
    let observed = try (findPath(edges: edges, from: "A", to: "C"))
    #expect(observed == ["A","B","C"])
}


@Test func examiner_sameNodeEmptyEdges() throws {
    let observed = try (findPath(edges: [], from: "A", to: "A"))
    #expect(observed == ["A"])
}

@Test func examiner_sameNodeWithExistingEdges() throws {
    let edges: [(String, String)] = [("A","B")]
    let observed = try (findPath(edges: edges, from: "B", to: "B"))
    #expect(observed == ["B"])
}

@Test func examiner_singleEdgeForwardDirection() throws {
    let edges: [(String, String)] = [("A","B")]
    let observed = try (findPath(edges: edges, from: "A", to: "B"))
    #expect(observed == ["A","B"])
}

@Test func examiner_unreachableReturnsNil() throws {
    let edges: [(String, String)] = [("A","B")]
    let observed = try (findPath(edges: edges, from: "A", to: "C"))
    #expect(observed == nil)
}

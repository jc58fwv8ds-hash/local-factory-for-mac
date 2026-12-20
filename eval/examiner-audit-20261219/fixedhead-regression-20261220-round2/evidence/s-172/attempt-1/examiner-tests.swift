import Foundation
import Testing
@testable import SetKit

@Test func examiner_PrecedenceUnionIntersectDiffersFromLeftToRight() throws {
    let observed = try (evaluateSet("{1,2} | {2} & {3}"))
    #expect(observed == [1, 2])
}

@Test func examiner_PrecedenceIntersectChainsLeftAssociative() throws {
    let observed = try (evaluateSet("{1,2} & {2,3} & {3,4}"))
    #expect(observed == [])
}

@Test func examiner_PrecedenceDiffChainsLeftAssociative() throws {
    let observed = try (evaluateSet("{1,2} - {2} - {1}"))
    #expect(observed == [])
}

@Test func examiner_PrecedenceDiffThenUnion() throws {
    let observed = try (evaluateSet("{1,2,3} - {2} | {4}"))
    #expect(observed == [1, 3, 4])
}

@Test func examiner_SpacesInsideSetLiteral() throws {
    let observed = try (evaluateSet("{ 1 , 2 }"))
    #expect(observed == [1, 2])
}

@Test func examiner_InvalidInputsReturnNil() throws {
    let observed = try (evaluateSet("{1,2 | 3}"))
    #expect(observed == nil)
}

@Test func examiner_SingleElementAndEmptySetBoundaries() throws {
    let observed = try (evaluateSet("{1,2} & {}"))
    #expect(observed == [])
}

@Test func examiner_ResultIsAlwaysSortedAndDeduplicated() throws {
    let observed = try (evaluateSet("{3,1,2} | {5,4}"))
    #expect(observed == [1, 2, 3, 4, 5])
}



@Test func examiner_CounterexampleBasicOpsAndPrecedence() throws {
    let r1 = evaluateSet("{1,2} | {2,3}")
    let r2 = evaluateSet("{1,2} & {2,3}")
    let r3 = evaluateSet("{1,2} - {2}")
    let r4 = evaluateSet("{1,2} - {2} - {1}")
    let r5 = evaluateSet("{42}")
    let observed = try ([r1, r2, r3, r4, r5])
    #expect(observed == [[1, 2, 3], [2], [1], [], [42]])
}

@Test func examiner_CounterexampleChainedIntersectLeftAssoc() throws {
    let result = evaluateSet("{1,2} & {2,3} & {3,4}")
    let observed = try (result)
    #expect(observed == [])
}

@Test func examiner_CounterexampleInvalidSyntaxCases() throws {
    let r1 = evaluateSet("")
    let r2 = evaluateSet("{1,2 | 3}")
    let r3 = evaluateSet("{1,,2}")
    let r4 = evaluateSet("{1,2} |")
    let r5 = evaluateSet("| {1,2}")
    let r6 = evaluateSet("{a,b}")
    let r7 = evaluateSet("{1,2} {3,4}")
    let observed = try ([r1, r2, r3, r4, r5, r6, r7])
    #expect(observed == [nil, nil, nil, nil, nil, nil, nil])
}

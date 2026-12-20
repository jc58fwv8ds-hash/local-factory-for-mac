import Foundation
import Testing
@testable import SetKit

@Test func examiner_intersectionPrecedenceOverUnion() throws {
    let observed = try (evaluateSet("{1,2} | {2,3} & {3,4}"))
    #expect(observed == [1, 2, 3])
}

@Test func examiner_intersectionPrecedenceOverDifference() throws {
    let observed = try (evaluateSet("{1,2,3} & {2,3,4} - {3}"))
    #expect(observed == [2])
}

@Test func examiner_differencePrecedenceOverUnion() throws {
    let observed = try (evaluateSet("{1,2} - {2} & {2,3}"))
    #expect(observed == [1])
}

@Test func examiner_leftAssociativityOfUnion() throws {
    let observed = try (evaluateSet("{1,2} | {3} | {4}"))
    #expect(observed == [1, 2, 3, 4])
}

@Test func examiner_whitespaceInsideLiterals() throws {
    let observed = try (evaluateSet("{ 1 , 2 }"))
    #expect(observed == [1, 2])
}

@Test func examiner_invalidInputsReturnNil() throws {
    let observed = try (evaluateSet("{1,2} | {3} extra"))
    #expect(observed == nil)
}

@Test func examiner_emptySetBoundaries() throws {
    let observed = try (evaluateSet("{1} - {}"))
    #expect(observed == [1])
}

@Test func examiner_unsortedLiteralsProduceSortedResult() throws {
    let observed = try (evaluateSet("{3,1,2} & {2,1}"))
    #expect(observed == [1, 2])
}








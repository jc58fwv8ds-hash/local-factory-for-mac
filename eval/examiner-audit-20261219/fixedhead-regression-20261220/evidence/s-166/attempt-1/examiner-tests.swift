import Foundation
import Testing
@testable import SheetKit

@Test func examiner_SelfReferenceReturnsNil() throws {
    let input = ["A1": "10", "B1": "=B1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == nil)
}

@Test func examiner_MissingReferenceInSingleRefReturnsNil() throws {
    let input = ["A1": "10", "B1": "=C1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == nil)
}

@Test func examiner_MissingReferenceInAdditionReturnsNil() throws {
    let input = ["A1": "10", "B1": "=A1+C1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == nil)
}

@Test func examiner_MutualCycleReturnsNil() throws {
    let input = ["A1": "10", "B1": "=C1", "C1": "=B1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == nil)
}

@Test func examiner_ThreeTermAdditionReturnsNil() throws {
    let input = ["A1": "10", "B1": "=A1+A1+A1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == nil)
}

@Test func examiner_NegativeIntegerAndNegativeSum() throws {
    let input = ["A1": "-3", "B1": "=A1+A1", "C1": "=A1+B1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == ["A1": -3, "B1": -6, "C1": -9])
}

@Test func examiner_SingleRefValue() throws {
    let input = ["A1": "10", "B1": "=A1"]
    let observed = try (evaluateSheet(input))
    #expect(observed == ["A1": 10, "B1": 10])
}

@Test func examiner_AllLiteralIntegersPreserved() throws {
    let input = ["A1": "0", "B1": "42", "C1": "-7"]
    let observed = try (evaluateSheet(input))
    #expect(observed == ["A1": 0, "B1": 42, "C1": -7])
}

@Test func examiner_counterexampleMissingAddendReference() throws {
    let result = evaluateSheet(["A1": "10", "B1": "=A1+Z99"])
    let observed = try (result)
    #expect(observed == nil)
}

@Test func examiner_counterexampleSelfReferenceCycle() throws {
    let result = evaluateSheet(["A1": "10", "B1": "=B1"])
    let observed = try (result)
    #expect(observed == nil)
}

@Test func examiner_counterexampleThreeTermAddition() throws {
    let result = evaluateSheet(["A1": "=A1+A1+A1"])
    let observed = try (result)
    #expect(observed == nil)
}

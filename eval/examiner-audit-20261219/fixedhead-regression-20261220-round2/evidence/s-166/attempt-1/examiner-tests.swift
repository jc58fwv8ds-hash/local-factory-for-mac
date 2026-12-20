import Foundation
import Testing
@testable import SheetKit

@Test func examiner_ZeroCellNameRejected() throws {
    let cells = ["A0": "10", "B1": "=A0"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_ReferenceToZeroCellNameRejected() throws {
    let cells = ["A0": "5"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_AdditionOperandValidationCreatesCycle() throws {
    let cells = ["A1": "10", "B1": "=A1+B1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_SelfReferenceCycle() throws {
    let cells = ["A1": "=A1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_NegativeIntegerLiteral() throws {
    let cells = ["A1": "-5", "B1": "=A1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A1": -5, "B1": -5])
}

@Test func examiner_ThreeCellCycle() throws {
    let cells = ["A1": "=B1", "B1": "=C1", "C1": "=A1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_InvalidFormatValueReturnsNil() throws {
    let cells = ["A1": "abc", "B1": "10"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}


@Test func examiner_AdditionOfNegativeAndPositive() throws {
    let cells = ["A1": "-3", "B1": "7", "C1": "=A1+B1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A1": -3, "B1": 7, "C1": 4])
}

@Test func examiner_CellNameKeysPreserved() throws {
    let cells = ["A1": "10", "B1": "=A1"]
    let observed = try (Set(evaluateSheet(cells)!.keys))
    #expect(observed == Set(["A1", "B1"]))
}

@Test func examiner_EmptyDictReturnsEmpty() throws {
    let observed = try (evaluateSheet([:]))
    #expect(observed == [:])
}

@Test func examiner_InvalidFormatReturnsNil() throws {
    let cells1 = ["A1": "hello"]
    let cells2 = ["A1": "=A1+B1+C1"]
    let cells3 = ["A1": "=+"]
    let observed = try (evaluateSheet(cells3))
    #expect(observed == nil)
}

@Test func examiner_InvariantPreservationOfKeys() throws {
    for input in [["A1": "10", "B1": "=A1"], ["A1": "0"], ["A1": "-5", "B1": "=A1"], ["A1": "10", "B1": "=A1", "C1": "=A1+B1"], ["A1": "=B1", "B1": "=A1"], ["A1": "10", "B1": "=C1"], ["A12": "10", "B1": "=A12"]] {
        do {
            let result = try (evaluateSheet(input))
            #expect(result == nil || Set(result!.keys) == Set(input.keys), "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(false, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_InvariantSingleLiteralRoundTrip() throws {
    for input in [["A1": "10"], ["A1": "0"], ["A1": "-5"], ["A1": "99"], ["A1": "abc"]] {
        do {
            let result = try (evaluateSheet(input))
            #expect(input.count == 1 && result != nil && result!.count == 1 && result!.values.first! == Int(input.values.first!)!, "invariant violated for input \(input): result \(result)")
        } catch {
            #expect(true, "threw for input \(input): \(error)")
        }
    }
}

@Test func examiner_LiteralValuePreservedInResult() throws {
    let cells = ["A1": "42"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A1": 42])
}

@Test func examiner_MissingReferenceReturnsNil() throws {
    let cells = ["A1": "10", "B1": "=C1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_MultiDigitRowNumbers() throws {
    let cells = ["A12": "10", "B1": "=A12"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A12": 10, "B1": 10])
}

@Test func examiner_NegativeLiteralAndReference() throws {
    let cells = ["A1": "-5", "B1": "=A1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A1": -5, "B1": -5])
}

@Test func examiner_RequestExampleFromSpec() throws {
    let cells = ["A1": "10", "B1": "=A1", "C1": "=A1+B1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A1": 10, "B1": 10, "C1": 20])
}

@Test func examiner_SelfReference() throws {
    let cells = ["A1": "=A1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_ZeroLiteralPreserved() throws {
    let cells = ["A1": "0", "B1": "=A1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == ["A1": 0, "B1": 0])
}

@Test func examiner_counterexampleAdditionOperandSelfReferenceCycle() throws {
    let cells = ["A1": "10", "B1": "=A1+B1"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_counterexampleInvalidCellNameAsDictKeyOnly() throws {
    let cells = ["A0": "5"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

@Test func examiner_counterexampleZeroRowCellNameAsKeyAndTarget() throws {
    let cells = ["A0": "10", "B1": "=A0"]
    let observed = try (evaluateSheet(cells))
    #expect(observed == nil)
}

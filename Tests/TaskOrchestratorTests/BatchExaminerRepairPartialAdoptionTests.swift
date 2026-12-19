import Foundation
import Testing
@testable import TaskOrchestrator

/// Partial repair adoption (chappy review 2026-12-20 (c)3/(d)3): filesLikelyRelevant is the
/// conservative, file-level independence check that decides whether a resolved bug's fix can be
/// kept when a different confirmed bug still fails after 3 rounds. Pure and offline — no model
/// calls — unlike repair() itself, which needs a live run to exercise end to end.
struct BatchExaminerRepairPartialAdoptionTests {
    let tests = """
    @Test func examiner_orderTotalCase() {
        let observed = try (orderTotal(items: []))
        #expect(observed == 0)
    }
    @Test func examiner_canFulfillCase() {
        let observed = try (canFulfill(order: [], stock: [:]))
        #expect(observed == true)
    }
    """
    let twoFiles = [
        "Sources/OrderKit/Order.swift": "public func orderTotal(items: [Int]) -> Int { 0 }",
        "Sources/OrderKit/Stock.swift": "public func canFulfill(order: [Int], stock: [String: Int]) -> Bool { true }",
    ]
    let oneFile = [
        "Sources/OrderKit/Order.swift":
            "public func orderTotal(items: [Int]) -> Int { 0 }\npublic func canFulfill(order: [Int], stock: [String: Int]) -> Bool { true }",
    ]

    @Test func distinctFunctionsInDifferentFilesAreIndependent() {
        let a = BatchExaminerStage.filesLikelyRelevant(to: "examiner_orderTotalCase", in: tests, candidateFiles: twoFiles)
        let b = BatchExaminerStage.filesLikelyRelevant(to: "examiner_canFulfillCase", in: tests, candidateFiles: twoFiles)
        #expect(a == ["Sources/OrderKit/Order.swift"])
        #expect(b == ["Sources/OrderKit/Stock.swift"])
        #expect(a.isDisjoint(with: b))
    }

    @Test func sameFileNeverCountsAsIndependent() {
        let a = BatchExaminerStage.filesLikelyRelevant(to: "examiner_orderTotalCase", in: tests, candidateFiles: oneFile)
        let b = BatchExaminerStage.filesLikelyRelevant(to: "examiner_canFulfillCase", in: tests, candidateFiles: oneFile)
        #expect(a == ["Sources/OrderKit/Order.swift"])
        #expect(b == a)
        #expect(!a.isDisjoint(with: b))
    }

    @Test func unknownCallsResolveToNoFilesRatherThanGuessing() {
        let relevant = BatchExaminerStage.filesLikelyRelevant(to: "examiner_orderTotalCase", in: tests,
            candidateFiles: ["Sources/Unrelated/Other.swift": "public func somethingElse() -> Int { 1 }"])
        #expect(relevant.isEmpty)
    }
}

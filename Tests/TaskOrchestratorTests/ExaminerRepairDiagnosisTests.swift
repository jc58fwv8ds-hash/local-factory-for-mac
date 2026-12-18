import Foundation
import Testing
@testable import TaskOrchestrator

struct ExaminerRepairDiagnosisTests {
    @Test func structuredBlockCarriesMeasuredValuesOnly() {
        let block = ExaminerRepairDiagnosis.structuredBlock(
            entries: [.init(test: "examiner_a", kind: "expectation", expression: "f(1)",
                            expected: "nil", observed: "18")],
            invariantRules: [(test: "examiner_b", rule: "名前が保たれる", violations: ["invariant violated for input ..a"])])
        #expect(block.contains("expected: nil") && block.contains("observed: 18"))
        #expect(block.contains("kind: invariant") && block.contains("名前が保たれる"))
        #expect(block.contains("blind-recomputed"))
    }

    @Test func diagnosisFieldsParseWithContinuationsAndMissingAreNamed() {
        let parsed = ExaminerRepairDiagnosis.parse("""
        CAUSE: the loop counts every row
          including excluded ones
        LOCATION: Sources/A/B.swift count()
        FIX_PLAN: filter before counting
        """)
        #expect(parsed["CAUSE"] == "the loop counts every row including excluded ones")
        #expect(parsed["LOCATION"] == "Sources/A/B.swift count()")
        #expect(ExaminerRepairDiagnosis.missingFields(parsed) == ["RECHECK"])
        #expect(ExaminerRepairDiagnosis.parse("no fields here").isEmpty)
    }

    @Test func diagnosisAskNamesDimensionsAndPreviousAttempts() {
        let first = ExaminerRepairDiagnosis.diagnosisAsk(objective: "obj", feedbackHead: "fb",
                                                         previousAttempts: [], map: "{}")
        #expect(first.contains("CAUSE:") && first.contains("RECHECK:"))
        #expect(first.contains("included/excluded") && first.contains("Character vs unicode scalar"))
        #expect(!first.contains("Previous repair attempts"))
        let second = ExaminerRepairDiagnosis.diagnosisAsk(objective: "obj", feedbackHead: "fb",
                                                          previousAttempts: ["- round 1: still failing"],
                                                          map: "{}")
        #expect(second.contains("round 1: still failing"))
        #expect(second.contains("differ from it in mechanism"))
    }

    @Test func attemptSummaryRecordsCauseFilesAndObservedAfter() {
        let summary = ExaminerRepairDiagnosis.attemptSummary(
            round: 2, diagnosis: ["CAUSE": "c", "FIX_PLAN": "p"], files: ["Sources/A/B.swift"],
            stillFailing: ["examiner_a"], observedAfter: ["examiner_a: expected nil, observed 18"])
        #expect(summary.contains("round 2") && summary.contains("cause stated: c"))
        #expect(summary.contains("still failing: examiner_a") && summary.contains("observed 18"))
    }
}

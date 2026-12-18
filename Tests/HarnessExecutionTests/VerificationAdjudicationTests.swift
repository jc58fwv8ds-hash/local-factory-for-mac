import Foundation
import HarnessCore
import Testing
@testable import HarnessExecution

struct VerificationAdjudicationTests {
    @Test func independentFailureClasses() {
        let start = "Test run started\n"
        #expect(VerificationAdjudication.classify(output: start + "Expectation failed: SECRET").kind == .assertion)
        #expect(VerificationAdjudication.classify(output: start + "exited with unexpected signal code 5").kind == .signal)
        #expect(VerificationAdjudication.classify(output: start, crashReportMatched: true).kind == .crash)
        #expect(VerificationAdjudication.classify(output: start, timedOut: true).kind == .timeout)
        #expect(VerificationAdjudication.classify(output: "sandbox-exec: sandbox_apply: denied").kind == .isolation)
        #expect(VerificationAdjudication.classify(output: "Sandbox: worker deny(1) file-write").kind == .isolation)
        #expect(VerificationAdjudication.classify(output: "failed to load test bundle").kind == .infrastructure)
        #expect(VerificationAdjudication.classify(output: "error 1").kind == .unknown)
        #expect(VerificationAdjudication.classify(output: "signal 5").kind == .unknown)
    }
    @Test func denialOverridesRuntimeAndNeverRepairs() {
        let v = VerificationAdjudication.classify(output: "Test run started\nexited with unexpected signal code 9\nSandbox: worker deny(1)")
        #expect(v.kind == .isolation)
        #expect(!v.runtimeRepairEligible)
    }
    @Test func promptCannotContainHiddenEvidenceOrInferSignalCause() {
        let v = VerificationAdjudication.classify(output: "Test run started\nexited with unexpected signal code 5\nSECRET_HIDDEN_INPUT expected 731")
        let p = RuntimeRepair.feedback(verdict: v, diff: "+ own edit")
        #expect(v.runtimeRepairEligible)
        #expect(!p.contains("SECRET") && !p.contains("731") && !p.contains("overflow"))
        #expect(p.contains("TEST_RUNTIME_SIGNAL"))
    }
    @Test func interruptedRunIsTimeoutAndRepairableOnlyWithIntegrity() {
        let v = VerificationAdjudication.interruptedVerdict(error: "interrupted",
            protectedIntegrity: true, stableIntegrity: true)
        #expect(v?.kind == .timeout)
        #expect(v?.runtimeRepairEligible == true)
        #expect(VerificationAdjudication.interruptedVerdict(error: "interrupted",
            protectedIntegrity: false, stableIntegrity: true) == nil)
        #expect(VerificationAdjudication.interruptedVerdict(error: "other",
            protectedIntegrity: true, stableIntegrity: true) == nil)
        let feedback = RuntimeRepair.feedback(verdict: v!, diff: "+ while true {}")
        #expect(feedback.contains("did not finish") && feedback.contains("termination is obvious"))
    }
    @Test func budgetDoesNotGrow() {
        var budget = RequirementCoverage.Budget()
        let runtime = budget.consume(.runtimeRepair)
        let runtimeAgain = budget.consume(.runtimeRepair)
        let compiler = budget.consume(.compilerRepair)
        let replanOverCap = budget.consume(.requirementReplan)
        #expect(runtime)
        #expect(!runtimeAgain)
        #expect(compiler)
        #expect(!replanOverCap)
        #expect(RequirementCoverage.Budget.taskLimit == 2)
    }
    @Test func fingerprintsIgnoreOrderNotChangedMeaning() {
        func p(_ file: String, _ new: String) -> FileChangeProposal {
            .init(relativePath: file, originalContent: "old", proposedContent: new,
                  diffLines: [], summary: .init(addedLineCount: 1, removedLineCount: 1))
        }
        #expect(RuntimeRepair.fingerprint([p("a", "x"), p("b", "y")]) == RuntimeRepair.fingerprint([p("b", "y"), p("a", "x")]))
        #expect(RuntimeRepair.fingerprint([p("a", "x")]) != RuntimeRepair.fingerprint([p("a", "y")]))
    }

    @Test func nearDuplicateIgnoresCosmeticsButNotRealFixes() {
        func p(_ new: String) -> FileChangeProposal {
            .init(relativePath: "Sources/A/B.swift",
                  originalContent: "func f() -> Int {\n    0\n}\n",
                  proposedContent: new, diffLines: [],
                  summary: .init(addedLineCount: 1, removedLineCount: 1))
        }
        let first = p("func f() -> Int {\n    let xs = [1, 2, 3]\n    return xs.filter { $0 > 1 }.count\n}\n")
        let cosmetic = p("func f() -> Int {\n    // count the big ones\n    let xs = [1, 2, 3]\n        return xs.filter { $0 > 1 }.count\n}\n")
        let boundaryFix = p("func f() -> Int {\n    let xs = [1, 2, 3]\n    return xs.filter { $0 >= 1 }.count\n}\n")
        let different = p("func f() -> Int {\n    return [1, 2, 3].reduce(0, +)\n}\n")
        #expect(RuntimeRepair.changeSimilarity([first], [first]) == 1)
        #expect(RuntimeRepair.isNearDuplicate([cosmetic], [first]))
        #expect(!RuntimeRepair.isNearDuplicate([boundaryFix], [first]))
        #expect(!RuntimeRepair.isNearDuplicate([different], [first]))
        #expect(RuntimeRepair.changeSimilarity([different], [first]) < 0.85)
    }

    @Test func planSimilarityIgnoresRationaleWording() {
        func plan(_ rationale: String, example: String) -> RequirementCoveragePlan {
            .init(requirements: [.init(requirement: "count eligible rows", relevant_symbols: ["count"],
                                       editable_targets: ["Sources/A/B.swift"], read_only_evidence: [],
                                       rationale: rationale, coverage: "complete", example: example)])
        }
        let a = plan("because reasons", example: "rows [a, b] -> 1")
        let reworded = plan("an entirely different explanation in other words", example: "rows [a, b] -> 1")
        let changed = plan("because reasons", example: "rows [a, b, c] -> 3 eligible only")
        #expect(RequirementCoverage.planSimilarity(a, reworded) == 1)
        #expect(RequirementCoverage.planSimilarity(a, changed) < RequirementCoverage.planDuplicateThreshold)
    }

    @Test func verificationFeedbackNamesDimensionsWithoutLeakingCases() {
        let plan = RequirementCoveragePlan(requirements: [
            .init(requirement: "count eligible rows", relevant_symbols: ["count"],
                  editable_targets: ["Sources/A/B.swift"], read_only_evidence: [],
                  rationale: "r", coverage: "complete", example: "rows -> 1")])
        let feedback = RequirementCoverage.verificationFeedback(previousPlan: plan, diff: "diff")
        #expect(feedback.contains("included in") && feedback.contains("tie-breaking"))
        #expect(feedback.contains("invalid or empty") && feedback.contains("representation"))
        #expect(feedback.contains("will be rejected"))
        #expect(feedback.contains("rolled back") && feedback.contains("never from your"))
        #expect(feedback.contains("misremembered formula"))
    }
}

import Foundation
import HarnessCore
import HarnessExecution
import Testing
@testable import TaskOrchestrator

/// 2026-12-15 success measurement: the failures were recovery paths, not first passes —
/// a rejected proposal with no observation back (pm-01), a clause replan spent on one
/// failure kind then terminal on a different one (s-03), and a replan that reproduced
/// the rejected change (s-12). These pin the bounded observation rounds that answer them.
struct BatchRecoveryFeedbackTests {
    func batch(edits: [(String, String, String, String)]) throws -> StructuredEditBatch {
        let object: [String: Any] = ["edits": edits.map {
            ["operation": $0.0, "file": $0.1, "expected_old_text": $0.2, "new_text": $0.3]
        }]
        return try JSONDecoder().decode(StructuredEditBatch.self,
            from: JSONSerialization.data(withJSONObject: object))
    }

    @Test func aWholeFileRewriteIsRejectedWithTheCountsShown() throws {
        let old = (1...69).map { "line \($0)" }.joined(separator: "\n")
        let new = (1...85).map { "changed \($0)" }.joined(separator: "\n")
        let observation = try #require(BatchProposalStage.rejectionFeedback(
            StructuredEditError.scopeViolation,
            batch: try batch(edits: [("replace_exact", "Sources/Kit/Search.swift", old, new)]),
            editable: ["Sources/Kit/Search.swift"], protected: [], appendOnly: [],
            maxEdits: 8, maxLines: 26))
        #expect(observation.contains("154 lines") && observation.contains("at most 26"))
        #expect(observation.contains("do not rewrite whole files"))
    }

    @Test func scopeAndCountViolationsAreNamed() throws {
        let observation = try #require(BatchProposalStage.rejectionFeedback(
            StructuredEditError.scopeViolation,
            batch: try batch(edits: [("replace_exact", "Sources/Kit/Other.swift", "a", "b"),
                                 ("replace_exact", "Tests/KitTests/T.swift", "a", "b"),
                                 ("frobnicate", "Sources/Kit/Search.swift", "a", "b")]),
            editable: ["Sources/Kit/Search.swift"], protected: ["Tests/KitTests/T.swift"],
            appendOnly: [], maxEdits: 2, maxLines: 100))
        #expect(observation.contains("3 edits; at most 2"))
        #expect(observation.contains("outside EDITABLE: Sources/Kit/Other.swift"))
        #expect(observation.contains("protected files"))
        #expect(observation.contains("1 edit(s) were invalid"))
    }

    @Test func failuresOtherStagesHandleAreNotIntercepted() throws {
        let b = try batch(edits: [("replace_exact", "Sources/Kit/Search.swift", "a", "b")])
        #expect(BatchProposalStage.rejectionFeedback(StructuredEditError.ambiguousAnchor, batch: b,
            editable: ["Sources/Kit/Search.swift"], protected: [], appendOnly: [],
            maxEdits: 8, maxLines: 26) == nil)
        struct Other: Error {}
        #expect(BatchProposalStage.rejectionFeedback(Other(), batch: b,
            editable: [], protected: [], appendOnly: [], maxEdits: 8, maxLines: 26) == nil)
    }

    @Test func theNewRecoveryRoundsAreSingleUseAndOutsideTheCap() {
        var budget = RequirementCoverage.Budget()
        let steps = [budget.consume(.clauseReplan), budget.consume(.clauseReplanFollowUp),
                     budget.consume(.clauseReplanFollowUp), budget.consume(.proposalRepair),
                     budget.consume(.proposalRepair), budget.consume(.repeatedReplan),
                     budget.consume(.repeatedReplan), budget.consume(.requirementReplan)]
        #expect(steps == [true, true, false, true, false, true, false, true])
    }
}

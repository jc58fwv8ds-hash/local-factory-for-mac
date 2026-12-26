import Foundation
import HarnessCore

extension RequirementCoverage {
    public enum Recovery: String, Codable, Sendable, CaseIterable {
        case runtimeRepair
        case contextReplan, compilerRepair, requirementReplan, clauseReplan
        case targetReplan
        /// One re-proposal after an anchor that did not occur exactly once, with deterministic match diagnostics.
        case anchorRepair
        /// Further compiler repairs while each one gets past the last error (2026-11-04: all 3 compile failures of the c2/c3
        /// runs had fixed their error and met a new one, and were stopped there). Two at most; a repeated error ends them.
        case compilerFollowUp1, compilerFollowUp2
        /// One compiler repair of the second attempt's proposal (after a requirement replan or runtime repair). Recorded
        /// c2-12 / c2-10 / c1-20: the first attempt's repair compiled, the replan repeated the same kind of compile error
        /// and the task stopped only because the single compilerRepair was spent. Outside the cap like anchorRepair; the
        /// attempt count (2) still bounds it.
        case replanCompilerRepair
        /// One follow-up after the tests pass when replaced code still exists elsewhere (LeftoverClones). Kept only if it
        /// builds and the tests still pass. Outside the cap like anchorRepair.
        case leftoverRepair
        /// One fix after the tests pass when an independent examiner test fails and a second call confirms the expectation
        /// follows from the request. Kept only if it builds and the tests still pass. Outside the cap like anchorRepair.
        case examinerRepair
        /// One re-proposal after an edit list that was cut off at the output limit (it did not decode; retried with twice
        /// the output budget) or that used append_block on an existing file. Recorded 2026-10-25: c2-10/c2-17 (125B MoE)
        /// and c2-12/c2-15/c3-03 (27B) stopped on a cut-off list; c2-06/c2-15/c3-03 (125B MoE) appended to existing files.
        /// Outside the cap like anchorRepair.
        case formatRepair
        /// One follow-up after the tests pass when functions the change left alone use a name whose code it changed
        /// (UntouchedCallers); only edits inside those functions are kept, and only if it builds and the tests still pass.
        /// Outside the cap like anchorRepair.
        case callerRepair
        /// One follow-up after the tests pass when the code the change added has a known Swift pitfall (SwiftPitfalls);
        /// only edits inside those functions are kept, and only if it builds and the tests still pass. Outside the cap.
        case pitfallRepair
        /// One re-proposal after the edit list itself was rejected (scope / line / edit-count limits, a file
        /// outside EDITABLE, an invalid operation), with the deterministic rejection diagnostics handed back as
        /// an observation. Recorded 2026-12-15 (pm-01): a whole-file rewrite of 154 lines against a 26-line
        /// budget was rejected with no recovery at all, although the model was never told the counts.
        /// Outside the cap like formatRepair: it is the form of the answer, not a semantic repair.
        case proposalRepair
        /// One further clause replan when the replanned plan fails for a *different* reason than the replan
        /// before it (progress, like compilerFollowUp). Recorded 2026-12-15 (s-03): the single clauseReplan
        /// was spent on a plan self-contradiction, the next plan regressed to incomplete, and the task ended
        /// although that new failure had never been shown to the model. A repeated reason still stops.
        /// Outside the cap; the plan loop (3) still bounds it.
        case clauseReplanFollowUp
        /// One further attempt when a replan reproduced the rejected change exactly: the repetition itself is
        /// handed back as an observation and the model must re-derive instead of resubmitting. Recorded
        /// 2026-12-15 (s-12). Outside the cap; the attempt count (3, reachable only this way) bounds it.
        case repeatedReplan
        /// One further re-proposal when the repaired edit list is rejected for a *different*
        /// deterministic reason than the first rejection (progress, like clauseReplanFollowUp).
        /// Recorded 2026-12-17 diagnosis: proposal-rejected failures s-33/s-37 were solvable
        /// by the raw model in one shot, so a second, differently-diagnosed refusal must be
        /// shown to the model instead of ending the task. Outside the cap; the proposal
        /// queue still bounds it.
        case proposalRepairFollowUp
        /// One further requirement replan when the second attempt also fails verification:
        /// the boundary-enumeration feedback is new information the model has not seen.
        /// Recorded 2026-12-17 diagnosis: verification failures s-30/s-80 were solvable raw.
        /// Outside the cap; the attempt count (3) bounds it.
        case verificationFollowUp
        /// One further anchor repair when a later attempt's proposal again misses its
        /// anchor after the single anchorRepair was spent in an earlier attempt
        /// (2026-12-17 s-72). Outside the cap; attempt count bounds it.
        case anchorRepairFollowUp
    }

    /// Clause Coverage Gate: every mandatory clause must be cited by a requirement that
    /// has existing editable targets or an explicit no-change reason. A requirement's own
    /// "complete" label is not enough; nested clauses (e.g. a parenthetical inside a
    /// sentence) must be cited explicitly — citing the enclosing sentence does not cover them.
    public struct ClauseCoverage: Sendable, Equatable {
        public let objectiveClauseCount: Int
        public let mandatory: [String]
        public let covered: [String]
        public let uncovered: [String]
        public let unknownCitations: [String]
        public var complete: Bool { uncovered.isEmpty }
    }

    public static func clauseCoverage(_ plan: RequirementCoveragePlan, clauses: [ObjectiveClause],
                                      sources: [String: String]) -> ClauseCoverage {
        let ids = Set(clauses.map(\.clauseID))
        var covered = Set<String>(), unknown = Set<String>()
        for item in plan.requirements {
            let targets = item.editable_targets.filter { !$0.isEmpty }
            let grounded = (!targets.isEmpty && targets.allSatisfy { sources[$0] != nil })
                || (targets.isEmpty && !(item.no_change_reason ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
            for id in item.source_clause_ids {
                if !ids.contains(id) { unknown.insert(id); continue }
                if grounded { covered.insert(id) }
            }
        }
        let mandatory = clauses.filter(\.mandatoryCandidate).map(\.clauseID)
        return .init(objectiveClauseCount: clauses.count, mandatory: mandatory,
                     covered: mandatory.filter(covered.contains), uncovered: mandatory.filter { !covered.contains($0) },
                     unknownCitations: unknown.sorted())
    }

    /// Replan feedback naming, per uncovered requirement, the actual defect: a missing
    /// target/no-change reason, a coverage label that is not "complete", and/or symbols
    /// owned by read-only files the plan did not account for. A requirement that already
    /// has targets must not be told it has none (recorded 2026-12-16, s-45/s-46/s-53).
    public static func incompleteFeedback(_ assessment: Assessment, editable: [String] = []) -> String {
        let details = assessment.uncoveredDetails.isEmpty
            ? assessment.uncovered.map { Uncovered(requirement: $0, missingTargetOrReason: true,
                                                   coverage: "complete", unaccountedOwners: []) }
            : assessment.uncoveredDetails
        let listed = details.map { detail -> String in
            var defects: [String] = []
            if detail.missingTargetOrReason { defects.append("no editable target and no no_change_reason") }
            if detail.coverage != "complete" {
                defects.append("coverage is \"\(detail.coverage)\", not \"complete\"")
            }
            if !detail.unaccountedOwners.isEmpty {
                defects.append("relies on symbols owned by READ-ONLY files it did not account for: "
                    + "\(detail.unaccountedOwners.joined(separator: ", "))")
            }
            return "\"\(detail.requirement)\" (\(defects.joined(separator: "; ")))"
        }.joined(separator: ", ")
        var feedback = "These requirements are not covered yet: \(listed). "
        if details.contains(where: \.missingTargetOrReason) {
            feedback += "For each requirement with no editable target and no no_change_reason, give it "
                + "editable_targets naming the file that will change"
                + (editable.isEmpty ? " (from EDITABLE)" : " — the EDITABLE files are: \(editable.joined(separator: ", "))")
                + ", or — if it only requires keeping something unchanged — "
                + "empty editable_targets and a concrete no_change_reason. A requirement that needs a code "
                + "change must name its file; leaving both empty rejects the whole plan. "
        }
        if details.contains(where: { $0.coverage != "complete" }) {
            feedback += "coverage describes the plan, not the current code: once a requirement is fully "
                + "specified by its editable_targets (or its no_change_reason), set its coverage to "
                + "\"complete\". The current code not yet satisfying the requirement is expected — that is "
                + "what the edit is for — and is not a reason to write \"incomplete\" or \"uncertain\"; "
                + "keep a non-complete coverage only if something is still unspecified, and fix that "
                + "specification (targets or reason) instead. "
        }
        if details.contains(where: { !$0.unaccountedOwners.isEmpty }) {
            feedback += "For symbols owned by READ-ONLY files, list the owning file in editable_targets "
                + "only if it must change; otherwise cite it in read_only_evidence and explain."
        }
        return feedback.trimmingCharacters(in: .whitespaces)
    }

    /// Uncovered-clause replan feedback: objective clauses and the model's own plan only.
    /// Clause replan merge: a replan that covers the missing clauses but drops clauses the previous (ready) plan covered
    /// keeps the previous plan's requirements for exactly those dropped clauses. The merged plan is assessed again by the
    /// caller, so carried-over requirements pass the same target and clause checks as new ones.
    public static func carryingOver(_ plan: RequirementCoveragePlan, previous: RequirementCoveragePlan,
                                    uncovered: [String]) -> RequirementCoveragePlan {
        let missing = Set(uncovered)
        let carried = previous.requirements.filter { !missing.isDisjoint(with: $0.source_clause_ids) && !plan.requirements.contains($0) }
        return RequirementCoveragePlan(requirements: plan.requirements + carried)
    }

    public static func clauseReplanFeedback(_ coverage: ClauseCoverage, clauses: [ObjectiveClause]) -> String {
        let missing = clauses.filter { coverage.uncovered.contains($0.clauseID) }
            .map { "\($0.clauseID): \($0.exactSourceText)" }.joined(separator: " | ")
        return "These mandatory objective clauses are not cited by any requirement that has editable targets or a "
            + "no-change reason: \(missing). Re-plan so every mandatory clause ID appears in source_clause_ids of at "
            + "least one requirement; if a clause needs no code change, cite it in a requirement with empty "
            + "editable_targets and a no_change_reason."
    }

    /// One use per recovery kind and a task-wide cap, so kinds cannot be chained
    /// into an effectively unbounded retry loop. The anchor repair (a re-proposal with deterministic match
    /// diagnostics) is single-use like every kind but does not count toward the cap, so it never takes away a
    /// later compiler, runtime or requirement repair.
    public struct Budget: Sendable, Equatable {
        public static let taskLimit = 2
        static let uncapped: Set<Recovery> = [.anchorRepair, .compilerFollowUp1, .compilerFollowUp2, .replanCompilerRepair, .leftoverRepair, .examinerRepair, .formatRepair, .callerRepair, .pitfallRepair, .proposalRepair, .clauseReplanFollowUp, .repeatedReplan, .proposalRepairFollowUp, .verificationFollowUp, .anchorRepairFollowUp]
        public private(set) var used: [Recovery] = []
        public init() {}
        public func allows(_ kind: Recovery) -> Bool {
            !used.contains(kind) && (Self.uncapped.contains(kind) || used.filter { !Self.uncapped.contains($0) }.count < Self.taskLimit)
        }
        public mutating func consume(_ kind: Recovery) -> Bool {
            guard allows(kind) else { return false }
            used.append(kind); return true
        }
    }
}

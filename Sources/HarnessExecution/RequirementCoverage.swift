import Foundation
import HarnessCore

/// Harness-side, mechanical checks of a RequirementCoveragePlan, under-escalation
/// detection, bounded recovery budget, and leak-free replan prompts.
public enum RequirementCoverage {
    public enum Status: String, Codable, Sendable {
        /// Every requirement has editable targets or an explicit no-change reason.
        case ready
        /// The plan names existing non-editable files as edit targets: the Harness must
        /// verify them with ContextEscalation before any promotion.
        case planRequestsEscalation
        /// A requirement lacks a target/no-change reason (or touches symbols owned by
        /// read-only evidence it did not account for) while related evidence exists.
        case needsContextReplan
        /// Uncovered and no related evidence: the task cannot proceed.
        case incomplete
    }

    /// Why one uncovered requirement was not satisfied, so replan feedback can name
    /// the actual defect instead of guessing one (recorded 2026-12-16, s-45/s-46/s-53:
    /// requirements with editable targets but coverage "incomplete" were told they had
    /// no target, and the replan repeated the same label).
    public struct Uncovered: Sendable, Equatable {
        public let requirement: String
        /// No existing editable target and no (empty-target) no-change reason.
        public let missingTargetOrReason: Bool
        /// The coverage label the plan gave it; "complete" is required.
        public let coverage: String
        /// Read-only files declaring symbols it relies on, neither edited nor cited.
        public let unaccountedOwners: [String]
    }

    public struct Assessment: Sendable, Equatable {
        public let status: Status
        public let requestedFiles: [String]
        public let uncovered: [String]
        public let uncoveredDetails: [Uncovered]
        public let relatedEvidence: [String]
        public let invalidTargets: [String]
    }

    public static func assess(_ plan: RequirementCoveragePlan, editable: Set<String>, readOnly: Set<String>,
                              sources: [String: String]) -> Assessment {
        var requested = Set<String>(), invalid = Set<String>()
        var uncovered: [String] = [], uncoveredDetails: [Uncovered] = [], related = Set<String>()
        let owners = readOnly.reduce(into: [String: Set<String>]()) { result, path in
            result[path] = ContextRelationships.declarations(sources[path] ?? "").all
        }
        for item in plan.requirements {
            let targets = Set(item.editable_targets.filter { !$0.isEmpty })
            invalid.formUnion(targets.filter { sources[$0] == nil })
            requested.formUnion(targets.filter { !editable.contains($0) && sources[$0] != nil })
            let accounted = Set(item.read_only_evidence).union(targets)
            // Symbols the requirement relies on that only a read-only file declares,
            // and which the plan neither edits nor cites as read-only evidence.
            let symbols = Set(item.relevant_symbols.filter { $0.count >= 4 })
            // A symbol also declared by any editable file is not owned exclusively by read-only evidence.
            let declaredByTargets = Set(targets.union(editable).flatMap { ContextRelationships.declarations(sources[$0] ?? "").all })
            let unaccountedOwners = owners.filter { path, declared in
                !accounted.contains(path) && !declared.intersection(symbols).subtracting(declaredByTargets).isEmpty
            }.map(\.key)
            let hasTarget = !targets.isEmpty && targets.allSatisfy { sources[$0] != nil }
            let hasReason = targets.isEmpty && !(item.no_change_reason ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            let satisfied = item.coverage == "complete" && (hasTarget || hasReason) && unaccountedOwners.isEmpty
            guard !satisfied else { continue }
            uncovered.append(item.requirement)
            uncoveredDetails.append(.init(requirement: item.requirement,
                                          missingTargetOrReason: !(hasTarget || hasReason),
                                          coverage: item.coverage,
                                          unaccountedOwners: unaccountedOwners.sorted()))
            related.formUnion(unaccountedOwners)
            related.formUnion(item.read_only_evidence.filter(readOnly.contains))
        }
        let status: Status = !requested.isEmpty ? .planRequestsEscalation
            : uncovered.isEmpty && invalid.isEmpty ? .ready
            : !related.isEmpty ? .needsContextReplan : .incomplete
        return .init(status: status, requestedFiles: requested.sorted(), uncovered: uncovered,
                     uncoveredDetails: uncoveredDetails,
                     relatedEvidence: related.sorted(), invalidTargets: invalid.sorted())
    }

    /// Placeholder written for a new production file before the proposal edits it (anchor for replace_exact).
    public static let newFilePlaceholder = "import Foundation\n"
    public static let maximumNewFiles = 2

    /// New production files a plan may create: `Sources/<existing target>/<UpperCamelName>.swift`, directly inside a
    /// target directory that already holds sources; never tests, manifests, nested or protected paths; at most
    /// `maximumNewFiles` per task (including `alreadyCreated`). Anything else stays an invalid target.
    public static func creatableFiles(_ invalid: [String], sources: [String: String], protected: Set<String>,
                                      alreadyCreated: Int = 0) -> [String] {
        let targets = Set(sources.keys.compactMap { path -> String? in
            let parts = path.split(separator: "/")
            return parts.count == 3 && parts[0] == "Sources" ? String(parts[1]) : nil
        })
        // A name the package already declares means the plan guessed the file of an existing type (recorded c2-16:
        // "PayBreakdown.swift" while PayBreakdown lives elsewhere): never create a second, empty file for it.
        let declared = Set(sources.values.flatMap { ContextRelationships.declarations($0).types })
        let allowed = invalid.filter { path in
            let name = String((path.split(separator: "/").last ?? "").dropLast(6))
            guard !declared.contains(name) else { return false }
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            return parts.count == 3 && parts[0] == "Sources" && targets.contains(String(parts[1])) && sources[path] == nil
                && !protected.contains(path) && !parts[1].hasSuffix("Tests")
                && path.range(of: #"^Sources/[A-Za-z0-9_]+/[A-Z][A-Za-z0-9]*\.swift$"#, options: .regularExpression) != nil
        }.sorted()
        return Array(allowed.prefix(max(0, maximumNewFiles - alreadyCreated)))
    }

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

    /// Plan output contract (2026-12-17, integrated order: boundary enumeration +
    /// typed re-ask + plan output contract). Deterministic, model-independent checks
    /// of the plan's *form*: every requirement carries a concrete example with an
    /// expected result, clause citations name real clauses, and every numeric bound
    /// a mandatory clause states is exercised by at least one example (the boundary
    /// itself, not only values safely inside it). Gaps are observations for one
    /// bounded re-ask; they never terminate the task by themselves — execution
    /// evidence (build, tests, requirement gate) decides the result.
    public static func planContractGaps(_ plan: RequirementCoveragePlan, clauses: [ObjectiveClause]) -> [String] {
        var gaps: [String] = []
        let ids = Set(clauses.map(\.clauseID))
        for item in plan.requirements {
            let example = (item.example ?? "").trimmingCharacters(in: .whitespaces)
            if example.isEmpty {
                gaps.append("requirement \"\(item.requirement)\" has no example")
            } else if !example.contains("→") && !example.contains("->") {
                gaps.append("example for \"\(item.requirement)\" states no expected result (use \"input → result\")")
            }
            for id in item.source_clause_ids where !ids.isEmpty && !ids.contains(id) {
                gaps.append("requirement \"\(item.requirement)\" cites unknown clause \(id)")
            }
        }
        let examples = plan.requirements.compactMap(\.example).joined(separator: " ")
        let numberPattern = try? NSRegularExpression(pattern: "[0-9]+(\\.[0-9]+)?")
        let bounds = Set(clauses.filter(\.mandatoryCandidate).flatMap { clause -> [String] in
            let text = clause.exactSourceText
            return numberPattern?.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .compactMap { Range($0.range, in: text).map { String(text[$0]) } } ?? []
        })
        for bound in bounds.sorted() where !examples.contains(bound) {
            gaps.append("no example exercises the stated bound \(bound) itself (just below / at / just above)")
        }
        // Boundary positions the objective states in words (leading/trailing/empty/
        // maximum/minimum) must survive into the plan's requirements or examples.
        // Dropping one is how a boundary case becomes a false success: 2026-12-17
        // s-53 stated 先頭 and 末尾, the plan kept only 先頭, and "memo." slipped
        // through visible tests. Synonyms count; the re-ask is bounded and the
        // plan still proceeds on execution evidence if it persists.
        // In an example, not merely named in a requirement: s-53's replan named
        // 末尾 in the requirement while its examples still never exercised a
        // trailing dot, and the false success survived.
        let planText = examples.lowercased()
        let objectiveText = clauses.filter(\.mandatoryCandidate).map(\.exactSourceText)
            .joined(separator: " ").lowercased()
        let boundaryGroups: [(triggers: [String], representedBy: [String], label: String)] = [
            (["先頭", "冒頭", "最初", "leading", "first"], ["先頭", "冒頭", "最初", "leading", "first"], "leading/first （先頭）"),
            // 最後 is not a synonym here: "最後の「.」" (the last dot) is a different
            // boundary from 末尾 (a trailing dot), and conflating them is exactly
            // the s-53 drop.
            (["末尾", "trailing"], ["末尾", "trailing"], "trailing （末尾）"),
            (["前後"], ["前後", "leading", "trailing", "trim"], "both ends （前後）"),
            (["空文字", "空の", "空に", "空で", "空なら", "empty"], ["空", "empty", "\"\""], "empty （空）"),
            (["最大", "上限", "maximum"], ["最大", "上限", "maximum"], "maximum （最大）"),
            (["最小", "下限", "minimum"], ["最小", "下限", "minimum"], "minimum （最小）"),
        ]
        for group in boundaryGroups
        where group.triggers.contains(where: objectiveText.contains)
            && !group.representedBy.contains(where: planText.contains) {
            gaps.append("the objective states a \(group.label) boundary but no requirement or example covers it; "
                + "add that boundary case as \"input → expected result\"")
        }
        return Array(gaps.prefix(6))
    }

    public static func planContractFeedback(_ gaps: [String]) -> String {
        "Your plan does not meet the output contract: " + gaps.joined(separator: "; ")
            + ". Re-plan with the same requirements and targets, fixing only these: every example "
            + "enumerates its boundary cases (just below, exactly at, and just above each stated bound; "
            + "leading/trailing/empty/maximum/minimum positions the objective states) as \"input → expected result\", and every "
            + "source_clause_ids entry is an ID from the objective clauses shown."
    }

    public static func planPrompt(objective: String, editable: [String: String], readOnly: [String: String],
                                  feedback: String? = nil, clauses: [ObjectiveClause] = []) throws -> String {
        func json(_ files: [String: String]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: files, options: [.sortedKeys]), as: UTF8.self)
        }
        return """
        Plan before editing. Split the objective into at most 6 small requirements; keep every field to one short sentence. For each give:
        requirement; source_clause_ids (IDs of the objective clauses below that this requirement comes from); relevant_symbols (identifiers involved); editable_targets (files you will change for it);
        read_only_evidence (files you only read for it); rationale (why these targets satisfy it);
        example (concrete cases of this requirement with every input value and the expected result, in the objective's
        language, e.g. "合計がちょうど5000円の注文 → 送料0円"; enumerate the boundary cases the objective states —
        just below, exactly at, and just above each bound, plus leading/trailing/empty/maximum/minimum
        positions the objective states — separated by " / ");
        coverage: complete | incomplete | uncertain; no_change_reason when no file needs to change.
        coverage describes this plan, not the current code: write "complete" when the requirement is fully
        specified by its editable_targets (or by its no_change_reason) — the plan says exactly which files
        will change, or why none must. The current code not yet satisfying the requirement is expected (that
        is what the edit is for) and is never a reason to write "incomplete" or "uncertain"; use those only
        when you cannot yet specify the targets or the reason.
        Only EDITABLE files are writable now. If a READ-ONLY file must change to meet a requirement, list it in
        editable_targets; the Harness verifies the code relation before allowing it. Never list files you were not shown.
        no_change_reason is required: use "" when editable_targets is non-empty; for a requirement that only keeps
        something unchanged (for example "do not change the public API"), leave editable_targets empty and explain why
        no file must change.
        Every clause marked mandatory must be cited by at least one requirement. Parenthetical and conditional
        clauses are requirements too, not optional remarks.
        If a requirement states numeric bounds in words, any comparison expression you write for it must use
        exactly those numbers — every bound the words mention, and no bound they do not (words "from 3 to
        before 9" become 3 <= x && x < 9, never x < 9 alone or x < 10).
        \(feedback.map { "Harness feedback: \($0)\n" } ?? "")Objective: \(objective)
        Objective clauses: \(try clauseJSON(clauses))
        EDITABLE: \(try json(editable))
        READ-ONLY: \(try json(readOnly))
        Return JSON only: {"requirements":[...]}.
        """
    }

    static func clauseJSON(_ clauses: [ObjectiveClause]) throws -> String {
        let rows = clauses.map { ["id": $0.clauseID, "text": $0.exactSourceText, "type": $0.clauseType.rawValue,
                                  "mandatory": $0.mandatoryCandidate] as [String: Any] }
        return String(decoding: try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]), as: UTF8.self)
    }

    /// Harness-driven under-escalation replan: names only requirement text and file
    /// paths already shown to the model.
    public static func contextReplanFeedback(_ assessment: Assessment) -> String {
        """
        Your plan leaves these requirements without an editable target or no-change reason, or relies on symbols \
        owned by READ-ONLY files it did not account for: \(assessment.uncovered). Related READ-ONLY files: \
        \(assessment.relatedEvidence). Re-plan: list a READ-ONLY file in editable_targets only if it must change; \
        otherwise cite it in read_only_evidence and explain.
        """
    }

    /// Token similarity (0...1) of two coverage plans over what decides the work:
    /// requirement text, editable targets, relevant symbols and the worked example.
    /// Rationale wording is excluded — rewording the same plan is the same plan
    /// (chappy review 2026-12-18, blind-replan duplication).
    public static func planSimilarity(_ a: RequirementCoveragePlan, _ b: RequirementCoveragePlan) -> Double {
        func tokens(_ plan: RequirementCoveragePlan) -> [String: Int] {
            var counts: [String: Int] = [:]
            for item in plan.requirements {
                let text = ([item.requirement, item.example ?? ""] + item.editable_targets + item.relevant_symbols)
                    .joined(separator: " ")
                for token in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" }) {
                    counts[String(token), default: 0] += 1
                }
            }
            return counts
        }
        let (x, y) = (tokens(a), tokens(b))
        if x.isEmpty && y.isEmpty { return 1 }
        var intersection = 0, union = 0
        for key in Set(x.keys).union(y.keys) {
            intersection += min(x[key] ?? 0, y[key] ?? 0)
            union += max(x[key] ?? 0, y[key] ?? 0)
        }
        return union == 0 ? 1 : Double(intersection) / Double(union)
    }

    public static let planDuplicateThreshold = 0.92

    /// Verification-guided replan feedback. Deliberately abstract: never includes test
    /// names, assertions, expected values, hidden sources or diagnostics from tests.
    /// Staged disclosure (chappy review 2026-12-18): the fact of failure plus the
    /// abstract dimensions to re-audit, never the failing case itself — with no
    /// dimensions named the replan was blind and repeated the same logic.
    public static func verificationFeedback(previousPlan: RequirementCoveragePlan, diff: String) -> String {
        let plan = (try? String(decoding: JSONEncoder().encode(previousPlan), as: UTF8.self)) ?? "{}"
        return """
        Your previous change compiled, but verification found that some of the original requirements are not met. \
        The failing case is not shown. Your previous change has been rolled back: the files contain their \
        original contents again, and your previous diff below is NOT in the files. Every anchor text \
        must be copied exactly from the current file contents shown in the edit request, never from your \
        previous diff; return a complete new edit against the original code. \
        Re-audit every requirement against the objective along each of these \
        dimensions, and say in the plan which dimension you changed and why: (1) which inputs are included in \
        and excluded from each count, sum, group or selection; (2) ordering and tie-breaking, and whether \
        ranking is over the whole set or per group; (3) boundaries — just below, exactly at, and just above \
        each bound, and leading/trailing/empty positions; (4) invalid or empty input and what it must return; \
        (5) units and representation (characters vs scalars vs bytes, rounding, sign); \
        (6) any remembered formula, algorithm or constant — re-derive it and check it against a known \
        reference case stated in the objective, because a misremembered formula fails every case, \
        not one boundary. Walk one concrete \
        example per requirement through the new logic step by step; if the walk gives the same result as your \
        previous change on every dimension, the plan is a repeat and will be rejected. \
        Your previous plan: \(plan) Your previous diff: \(diff)
        """
    }
}

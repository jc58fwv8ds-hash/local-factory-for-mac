import Foundation
import HarnessCore
import HarnessExecution

/// Requirement Coverage Plan stage: the edit stage is entered only when every
/// requirement has an editable target or an explicit no-change reason.
enum BatchCoverageStage {
    enum Stop: Error { case planUnavailable, coverageIncomplete(String), promotionRejected, objectiveClauseUncovered([String]), targetCoverageFail(String) }

    static func plan(directory: URL, feedback: String?, objective: String, model: String, scope: inout BatchScope,
                     sources: inout [String: String], root: URL? = nil, protected: Set<String>, budget: inout RequirementCoverage.Budget,
                     promotionUsed: inout Bool, record: BatchRunRecord,
                     clauses: [ObjectiveClause] = [], targetCandidates: [RepositorySymbolIndex.Match] = [],
                     tests: [String: String] = [:]) async throws -> RequirementCoveragePlan {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var note = feedback
        var previousReady: RequirementCoveragePlan?
        var lastPlan: RequirementCoveragePlan?
        // Gate relaxation (2026-12-17 diagnosis): 6 of the 10 harness failures were
        // solvable by the raw model in one shot — the plan/clause/proposal gates, not
        // the model, stopped them. When the bounded replans are spent but editable
        // scope exists, the best plan proceeds as advisory and execution evidence
        // (scope-checked proposal, isolated build/test, requirement gate) decides.
        // The relaxation is recorded, never silent; with no editable file the gate
        // still stops, because no proposal could change anything.
        func relaxed(_ plan: RequirementCoveragePlan, reason: String) throws -> RequirementCoveragePlan {
            record.append("gateRelaxations", ["stage": "coverage", "reason": reason,
                "requirementCount": plan.requirements.count, "editable": scope.editable] as [String: Any])
            record.append("recoveryActions", "gateRelaxed(coverage:\(reason))")
            try record.save()
            return plan
        }
        // Recovery observations accumulate instead of replacing each other, and a replan that fails
        // for a different reason than the one before it earns one further round with the new failure
        // shown to the model; the same reason twice still stops (2026-12-15 s-03).
        var replanReasons: Set<String> = []
        // Plan duplication (2026-12-18 chappy review): a replan that resubmits the same
        // requirements/targets/examples in new words is the same plan. The similarity is
        // recorded and named in the next feedback; the bounded loop still stops it.
        var previousPlanInCall: RequirementCoveragePlan?
        var duplicateNote: String?
        func accumulate(_ observation: String) {
            note = [note, duplicateNote, observation].compactMap { $0 }.joined(separator: "\n")
            duplicateNote = nil
        }
        func consumeReplan(reason: String, budget: inout RequirementCoverage.Budget) -> Bool {
            guard !replanReasons.contains(reason) else { return false }
            let kind: RequirementCoverage.Recovery = replanReasons.isEmpty ? .clauseReplan : .clauseReplanFollowUp
            guard budget.consume(kind) else { return false }
            replanReasons.insert(reason)
            return true
        }
        for index in 1...3 {
            let readOnlyForModel = Dictionary(uniqueKeysWithValues: sources.filter { scope.readOnly.contains($0.key) }.map { file, source in
                let symbol = targetCandidates.filter { $0.file == file }
                    .sorted { $0.score == $1.score ? $0.symbol < $1.symbol : $0.score > $1.score }
                    .first?.symbol
                let others = scope.editable + scope.readOnly.filter { $0 != file }
                let relevant = EvidenceSnippet.identifiers(objective).sorted() + targetCandidates.map(\.symbol)
                    + others.flatMap { EvidenceSnippet.typeDeclarations(sources[$0] ?? "") }
                return (file, EvidenceSnippet.select(source: source, relevant: relevant,
                    contextReferences: Set(others.flatMap { EvidenceSnippet.identifiers(sources[$0] ?? "") }), matched: symbol))
            })
            let prompt = try RequirementCoverage.planPrompt(objective: objective,
                editable: sources.filter { scope.editable.contains($0.key) },
                readOnly: readOnlyForModel, feedback: note, clauses: clauses)
            record.increment("modelPlanCalls"); try record.save()
            // 2560, not 1536 (2026-10-11): with an example per requirement (#40) a Japanese plan ran past 1536 tokens and was
            // cut off mid-JSON (c2-13, planUnavailable).
            let response = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                messages: SharedContextMessages.messages(for: prompt), maximumOutputTokens: 2560, structuredOutput: .coveragePlan))
            try JSONSerialization.data(withJSONObject: ["response": response, "feedback": note ?? ""], options: [.prettyPrinted])
                .write(to: directory.appendingPathComponent("plan-\(index).json"), options: .atomic)
            guard var plan = try? JSONDecoder().decode(RequirementCoveragePlan.self, from: Data(response.utf8)) else {
                guard index < 3, consumeReplan(reason: "planUnavailable", budget: &budget) else {
                    throw Stop.planUnavailable
                }
                record.append("recoveryActions", "clauseReplan(planUnavailable)")
                record.increment("clauseReplanCount"); try record.save()
                accumulate("Your previous plan could not be read as the required JSON. Return the complete "
                    + "plan again as JSON only, in exactly the shape stated above, keeping every field short.")
                continue
            }
            var assessment = RequirementCoverage.assess(plan, editable: Set(scope.editable),
                readOnly: Set(scope.readOnly), sources: sources)
            // A plan may put a new type in a new file of an existing target (bounded, see creatableFiles). The Harness
            // writes a placeholder so the unchanged edit/transaction path applies and rolls back to it.
            if let root, !assessment.invalidTargets.isEmpty {
                let created = (record["createdFiles"] as? [String]) ?? []
                for file in RequirementCoverage.creatableFiles(assessment.invalidTargets, sources: sources,
                                                               protected: protected, alreadyCreated: created.count) {
                    let url = root.appendingPathComponent(file)
                    if !FileManager.default.fileExists(atPath: url.path) {
                        try RequirementCoverage.newFilePlaceholder.write(to: url, atomically: true, encoding: .utf8)
                    }
                    sources[file] = RequirementCoverage.newFilePlaceholder
                    scope.editable = Array(Set(scope.editable + [file])).sorted()
                    record.append("createdFiles", file)
                }
                try record.save()
                assessment = RequirementCoverage.assess(plan, editable: Set(scope.editable),
                    readOnly: Set(scope.readOnly), sources: sources)
            }
            var promotions: [[String: Any]] = []
            if assessment.status == .planRequestsEscalation && !promotionUsed {
                promotionUsed = true
                for file in assessment.requestedFiles {
                    // READ-ONLY evidence (including reverse references) is never promoted here: the edit
                    // request becomes a Target Coverage gap and only Target Replan validation can promote it.
                    if scope.nominationOnly.contains(file) || scope.readOnly.contains(file) {
                        promotions.append(["file": file, "accepted": false, "promoted": [String](),
                                           "routedTo": "TargetReplan", "rejection": "readOnlyEditRequestRouted"])
                        continue
                    }
                    let why = plan.requirements.filter { $0.editable_targets.contains(file) }.map(\.rationale).joined(separator: " / ")
                    let discoveryEvidence = TargetDiscoveryPolicy.promotionEvidence(file: file, plan: plan,
                        candidates: targetCandidates, sources: sources)
                    let decision = ContextEscalation.evaluate(.init(file: file, symbol: nil, why_needed: why.isEmpty ? "listed as editable target" : why,
                        relation: "listed as editable target in coverage plan", operation: "edit"), objective: objective,
                        targets: scope.editable, contextSet: scope.editable + scope.readOnly, sources: sources, protected: protected)
                    let accepted = decision.accepted || discoveryEvidence != nil
                    let promoted = accepted ? [file] : []
                    promotions.append(["file": file, "accepted": accepted, "promoted": promoted,
                                       "evidence": discoveryEvidence ?? decision.evidence[file] ?? [],
                                       "rejection": accepted ? "" : decision.rejection ?? ""])
                    if accepted { scope.apply(.init(added: [file], promoted: promoted)) }
                }
                assessment = RequirementCoverage.assess(plan, editable: Set(scope.editable),
                    readOnly: Set(scope.readOnly), sources: sources)
            }
            // Target Coverage: every requirement that needs a change must have an Editable Owner
            // before any proposal; a blocking gap gets one Target Replan or ends the task.
            let targetCoverage = TargetCoverage.assess(plan, objective: objective, editable: Set(scope.editable),
                readOnly: Set(scope.readOnly), sources: sources)
            record.append("targetCoverage", ["attemptDirectory": directory.lastPathComponent, "index": index,
                "entries": BatchTargetReplanStage.encode(targetCoverage)] as [String: Any])
            if !TargetCoverage.blockingGaps(targetCoverage).isEmpty {
                plan = try await BatchTargetReplanStage.replan(directory: directory, plan: plan, entries: targetCoverage,
                    objective: objective, model: model, scope: &scope, sources: sources, tests: tests,
                    protected: protected, budget: &budget, record: record)
                assessment = RequirementCoverage.assess(plan, editable: Set(scope.editable),
                    readOnly: Set(scope.readOnly), sources: sources)
            }
            record.append("coveragePlans", ["attemptDirectory": directory.lastPathComponent, "index": index,
                "plan": (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(plan))) ?? [:],
                "status": assessment.status.rawValue, "uncovered": assessment.uncovered,
                "relatedEvidence": assessment.relatedEvidence, "invalidTargets": assessment.invalidTargets,
                "planRequestedPromotions": promotions, "editable": scope.editable, "readOnly": scope.readOnly] as [String: Any])
            record["permittedFiles"] = scope.editable; record["readOnlyEvidence"] = scope.readOnly; try record.save()
            if let previousPlanInCall {
                let similarity = RequirementCoverage.planSimilarity(plan, previousPlanInCall)
                record.append("planSimilarities", ["attemptDirectory": directory.lastPathComponent,
                    "index": index, "similarity": similarity] as [String: Any]); try record.save()
                if similarity >= RequirementCoverage.planDuplicateThreshold {
                    duplicateNote = "Your new plan is substantively the same as the previous one (similarity "
                        + String(format: "%.2f", similarity) + ": same requirements, targets and examples). "
                        + "Rewording does not count as a replan. Change the substance: which inputs are "
                        + "included/excluded, ordering or tie-breaking, a boundary case, invalid/empty "
                        + "handling, or the worked example itself — and say which dimension changed."
                }
            }
            previousPlanInCall = plan
            lastPlan = plan
            switch assessment.status {
            case .ready:
                // Clause Coverage Gate: deterministic objective clauses, not the model's self-report.
                var coverage = RequirementCoverage.clauseCoverage(plan, clauses: clauses, sources: sources)
                if !coverage.complete, let previous = previousReady {
                    let merged = RequirementCoverage.carryingOver(plan, previous: previous, uncovered: coverage.uncovered)
                    let mergedCoverage = RequirementCoverage.clauseCoverage(merged, clauses: clauses, sources: sources)
                    let mergedStatus = RequirementCoverage.assess(merged, editable: Set(scope.editable),
                        readOnly: Set(scope.readOnly), sources: sources).status
                    if mergedStatus == .ready && mergedCoverage.uncovered.count < coverage.uncovered.count {
                        record.append("clauseCarryOver", ["index": index, "carried": merged.requirements.count - plan.requirements.count,
                            "uncoveredBefore": coverage.uncovered, "uncoveredAfter": mergedCoverage.uncovered] as [String: Any])
                        plan = merged; coverage = mergedCoverage
                    }
                }
                previousReady = plan
                record.append("clauseCoverageChecks", ["attemptDirectory": directory.lastPathComponent, "index": index,
                    "covered": coverage.covered, "uncovered": coverage.uncovered,
                    "unknownCitations": coverage.unknownCitations, "requirementCount": plan.requirements.count] as [String: Any])
                record["objectiveClauseCount"] = coverage.objectiveClauseCount
                record["mandatoryClauseCount"] = coverage.mandatory.count
                record["coveredClauseCount"] = coverage.covered.count
                record["uncoveredClauseIDs"] = coverage.uncovered
                record["requirementCount"] = plan.requirements.count
                record["finalClauseCoverage"] = "\(coverage.covered.count)/\(coverage.mandatory.count)"
                try record.save()
                if coverage.complete {
                    // Plan self-consistency: the words and the expression the plan wrote for
                    // itself must agree on the numbers (s-03: "5時から11時の手前" vs hour < 12).
                    // Observation only — one bounded replan hands the mismatch to the model to
                    // reconcile or explain; if the budget is spent the plan proceeds as-is and
                    // the usual verification still gates the result.
                    let contradictions = RequirementCoverage.planContradictions(plan, clauses: clauses)
                    if !contradictions.isEmpty {
                        record.append("planContradictions", contradictions.map {
                            ["requirement": $0.requirement, "proseNumbers": $0.proseNumbers,
                             "expressionNumbers": $0.expressionNumbers,
                             "unexplainedExpressionNumbers": $0.unexplainedExpressionNumbers,
                             "droppedProseNumbers": $0.droppedProseNumbers] as [String: Any]
                        })
                        try record.save()
                        if index < 3, consumeReplan(reason: "planSelfContradiction", budget: &budget) {
                            record.append("recoveryActions", "clauseReplan(planSelfContradiction)")
                            record.increment("clauseReplanCount")
                            accumulate(RequirementCoverage.planContradictionFeedback(contradictions))
                            continue
                        }
                    }
                    // Plan output contract: boundary enumeration + typed form. Bounded
                    // re-asks with the deterministic gaps — one follow-up when the same
                    // gap persists after the first re-ask (2026-12-17 s-53: the replan
                    // named the trailing boundary but still gave no trailing example,
                    // and the false success survived); if the budget is spent the plan
                    // proceeds and execution evidence decides (never a terminal gate).
                    let contractGaps = RequirementCoverage.planContractGaps(plan, clauses: clauses)
                    if !contractGaps.isEmpty {
                        record.append("planContractGaps", contractGaps)
                        try record.save()
                        let reason = replanReasons.contains("planContract") ? "planContractFollowUp" : "planContract"
                        if index < 3, consumeReplan(reason: reason, budget: &budget) {
                            record.append("recoveryActions", "clauseReplan(\(reason))")
                            record.increment("clauseReplanCount")
                            accumulate(RequirementCoverage.planContractFeedback(contractGaps))
                            continue
                        }
                    }
                    return plan
                }
                guard index < 3, consumeReplan(reason: "objectiveClauseUncovered", budget: &budget) else {
                    if !scope.editable.isEmpty { return try relaxed(plan, reason: "objectiveClauseUncovered:\(coverage.uncovered.joined(separator: ","))") }
                    record["extractionFailure"] = true
                    throw Stop.objectiveClauseUncovered(coverage.uncovered)
                }
                record.append("recoveryActions", "clauseReplan(OBJECTIVE_CLAUSE_UNCOVERED)")
                record.increment("clauseReplanCount")
                accumulate(RequirementCoverage.clauseReplanFeedback(coverage, clauses: clauses))
            case .planRequestsEscalation:
                // The requested files could not be promoted; show that refusal and let the model
                // re-plan inside EDITABLE instead of ending on it.
                guard index < 3, consumeReplan(reason: "promotionRejected", budget: &budget) else {
                    if !scope.editable.isEmpty { return try relaxed(plan, reason: "promotionRejected") }
                    throw Stop.promotionRejected
                }
                record.append("recoveryActions", "clauseReplan(promotionRejected)")
                record.increment("clauseReplanCount"); try record.save()
                accumulate("These files you listed as editable targets cannot be made editable: "
                    + "\(assessment.requestedFiles.joined(separator: ", ")). Re-plan using only EDITABLE "
                    + "files as targets, or give a concrete no_change_reason where no file must change.")
            case .incomplete:
                // One bounded replan when there is something editable to target; with an empty
                // EditableTargets set a replan cannot help (context failure) and is not attempted.
                guard !scope.editable.isEmpty, index < 3, consumeReplan(reason: "requirementWithoutTargetOrReason", budget: &budget) else {
                    if !scope.editable.isEmpty { return try relaxed(plan, reason: "coverageIncomplete") }
                    throw Stop.coverageIncomplete("no editable target or no-change reason, no related evidence")
                }
                record.append("recoveryActions", "clauseReplan(requirementWithoutTargetOrReason)")
                record.increment("clauseReplanCount")
                accumulate(RequirementCoverage.incompleteFeedback(assessment, editable: scope.editable))
            case .needsContextReplan:
                // Harness-driven under-escalation replan, once per task (shared with context_request).
                guard index < 3, budget.consume(.contextReplan) else {
                    if !scope.editable.isEmpty { return try relaxed(plan, reason: "underEscalationUnresolved") }
                    throw Stop.coverageIncomplete("under-escalation unresolved")
                }
                record.append("recoveryActions", "contextReplan(harnessDetectedUnderEscalation)")
                record["underEscalationDetected"] = true
                accumulate(RequirementCoverage.contextReplanFeedback(assessment))
            }
        }
        if let lastPlan, !scope.editable.isEmpty { return try relaxed(lastPlan, reason: "replanBudgetExhausted") }
        throw Stop.coverageIncomplete("replan budget exhausted")
    }
}

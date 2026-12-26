import Foundation
import HarnessCore
import HarnessExecution
import HarnessKernel

/// One request through plan -> edit -> isolated build/test -> repair -> requirement gate.
/// Source context comes from ContextSelector. Without `allowedFiles` (D2), write permission
/// is exactly the selected non-test, non-protected files: no task-specific allowlist.
package enum TaskOrchestrator {
    /// A resumed run undoes the edits of every attempt up to this one (`rollBackAll`).
    static let maximumAttempts = 4
    static func runTaskLogged(candidate: URL, root: URL, key: String, model: String, output: URL) async throws {
        guard root.path.hasPrefix(candidate.path + "/work/") else { throw Failure.scope }
        let task = try JSONDecoder().decode(Task.self, from: Data(contentsOf: root.appendingPathComponent("task.json")))
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let lease = try LocalExecutionLease(file: output.appendingPathComponent("runner.lock"))
        defer { withExtendedLifetime(lease) {} }
        let result = output.appendingPathComponent("result.json")
        guard !FileManager.default.fileExists(atPath: result.path) else {
            let recovery = await BatchRecoveryInspector().inspect(root: root,
                checkpoint: output.appendingPathComponent("proposal/checkpoint.json"))
            print("Existing batch: \(recovery.rawValue). No reapply, rollback or model retry performed.")
            throw Failure.alreadyStarted
        }
        // Inference Health Gate: nothing runs unless a small probe is healthy relative to the
        // known healthy baseline; an unhealthy start is ENVIRONMENT_INVALID, not a task result.
        let (preHealth, preVerdict) = try await InferenceHealthGate.check(model: model, context: "\(key):preTask")
        guard preVerdict.healthy else {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
            try JSONSerialization.data(withJSONObject: ["key": key, "classification": "ENVIRONMENT_INVALID",
                "phase": "preTaskHealthGate", "reasons": preVerdict.reasons, "measurement": Self.json(preHealth),
                "reference": Self.json(preVerdict.reference)], options: [.prettyPrinted, .sortedKeys])
                .write(to: output.appendingPathComponent("environment-invalid-\(stamp).json"), options: .atomic)
            print("Canary \(key): ENVIRONMENT_INVALID before start (\(preVerdict.reasons.joined(separator: ", "))). No task step ran.")
            throw Failure.environmentInvalid
        }
        InferenceEnvironment.shared.begin(reference: preVerdict.reference)
        try Data("started".utf8).write(to: output.appendingPathComponent("task-started"), options: .atomic)
        let start = Date()
        let editor = RecordedProjectFileEditor(directory: output.appendingPathComponent("edits"))
        let all = try await ProjectFileEditor().editableFiles(rootPath: root.path)
        var evidence: [ContextFileEvidence] = []
        for file in all where file.relativePath.hasSuffix(".swift") && !task.protectedFiles.contains(file.relativePath) {
            let document = try await editor.load(rootPath: root.path, relativePath: file.relativePath)
            evidence.append(.init(path: file.relativePath, source: document.content))
        }
        // Test sources are relation evidence for Target Replan only (symbol names; never shown to the model).
        var tests: [String: String] = [:]
        for file in all where file.relativePath.hasSuffix(".swift") && file.relativePath.contains("Tests/") && !task.protectedFiles.contains(file.relativePath) {
            tests[file.relativePath] = try await editor.load(rootPath: root.path, relativePath: file.relativePath).content
        }
        let clauses = ObjectiveClauses.segment(ClarifyQuestions.request(of: task.objective))   // not the answered points
        var sources = Dictionary(evidence.map { ($0.path, $0.source) }, uniquingKeysWith: { first, _ in first })
        let sourcesAtStart = sources
        let selection = ContextSelector.select(objective: task.objective, paths: evidence.map(\.path), evidence: evidence)
        let selected = Array(Set(selection.files + selection.tests + task.appendOnly)).sorted()
        let record = BatchRunRecord(url: result, start: start, values: ["phase": "contextSelected", "objective": task.objective,
            "selectedFiles": selected, "selectedTests": selection.tests, "selectionReasons": selection.reasons,
            "contextSeconds": Date().timeIntervalSince(start), "model": model, "modelProposalCount": 0,
            "modelPlanCalls": 0, "modelResult": "UNVERIFIED", "harnessResult": "UNVERIFIED", "fallbackUsed": false,
            "humanInterventionsDuringRun": 0, "recoveryActions": [String](), "underEscalationDetected": false,
            "modelFirstPass": "UNVERIFIED", "rollbackResult": RollbackOutcome.NOT_ATTEMPTED.rawValue, "modelCompilerRepair": "NOT_RUN", "modelRequirementReplan": "NOT_RUN",
            "escalation": "NOT_REQUESTED", "targetDiscoveryCount": 0, "modelTargetDiscoveryCalls": 0,
            "initialCandidates": BatchTargetDiscoveryStage.encode(selection.initialCandidates),
            "recoveryBudget": ["perKind": 1, "task": RequirementCoverage.Budget.taskLimit],
            "preTaskHealth": ["measurement": Self.json(preHealth), "verdict": Self.json(preVerdict)],
            "capabilityValid": true])
        try record.save()
        // Parent Kernel Run: each stage below is a durable step (resume: TaskOrchestrator+Resume).
        let ledger = try await OrchestratorLedger(directory: output.appendingPathComponent("kernel"), objective: task.objective, model: model)
        try await ledger.begin("context")
        // Readable context != editable scope: EditableTargets are the selector's targets;
        // evidence is read-only unless promoted through deterministic evidence.
        var scope = BatchScope(editable: task.allowedFiles ?? selection.targets.filter { !task.protectedFiles.contains($0) },
                               readOnly: [])
        scope.readOnly = selection.files.filter { !scope.editable.contains($0) && !task.protectedFiles.contains($0) }
        let uniqueSeedReferences = ReverseReferenceExpansion.discover(seeds: selection.initialCandidates,
            sources: sources, alreadySelected: Set(selection.files), protected: Set(task.protectedFiles))
        // Declaration seeds + retained strong candidates; same READ-ONLY bound, never editable.
        let reverseReferences = Array((uniqueSeedReferences + DeclarationSeedExpansion.expand(selected: selection.files,
            targets: Set(scope.editable), objective: task.objective, initialCandidates: selection.initialCandidates, sources: sources,
            protected: Set(task.protectedFiles), excluding: Set(uniqueSeedReferences.map(\.candidateFile)))).prefix(ReverseReferenceExpansion.maximumFiles))
        scope.readOnly = Array(Set(scope.readOnly + reverseReferences.map(\.candidateFile))).sorted()
        scope.nominationOnly = Set(reverseReferences.map(\.candidateFile))
        record["reverseReferenceExpansion"] = Self.json(reverseReferences)
        record["reverseReferenceAddedReadOnlyCount"] = reverseReferences.count
        record["protectedTestAssistedPromotion"] = 0
        var targetCandidates = selection.initialCandidates
        var targetDiscoveryBudget = TargetDiscoveryPolicy.Budget()
        // Production sources only: never test files, never the package manifest (it could drop or rewire test targets).
        let production = evidence.map(\.path).filter { $0.hasPrefix("Sources/") && !$0.split(separator: "/").contains("Tests") }.sorted()
        let packageScope = task.allowedFiles == nil && (task.scopeMode ?? "package") == "package"
            && production.reduce(0) { $0 + (sources[$1]?.utf8.count ?? 0) } <= Self.packageScopeLimitBytes
        if task.allowedFiles == nil && (task.scopeMode ?? "package") == "package" && !packageScope {
            record["scopeModeFallback"] = "packageTooLarge"
        }
        if packageScope { scope = BatchScope(nominationOnly: [], editable: production, readOnly: []) }
        if task.allowedFiles == nil && !packageScope && selection.needsTargetDiscovery {
            do {
                let discovered = try await BatchTargetDiscoveryStage.discover(objective: task.objective, clauses: clauses,
                    model: model, sources: sources, existing: targetCandidates,
                    budget: &targetDiscoveryBudget, record: record)
                targetCandidates = Array((targetCandidates + discovered).reduce(into: [String: RepositorySymbolIndex.Match]()) {
                    let key = $1.file + "\u{0}" + $1.symbol + "\u{0}" + $1.clauseID
                    if $0[key] == nil || $0[key]!.score < $1.score { $0[key] = $1 }
                }.values).sorted { $0.score == $1.score ? $0.file < $1.file : $0.score > $1.score }
                let additions = discovered.map(\.file).filter { !task.protectedFiles.contains($0) && !scope.editable.contains($0) }
                scope.readOnly = Array(Set(scope.readOnly + additions).sorted().prefix(5))
            } catch {
                record["phase"] = "failed:targetDiscovery"; record["failureClass"] = "CONTEXT_FAIL"
                record["error"] = String(describing: error); record["modelResult"] = "UNVERIFIED"
                record["harnessResult"] = "HARNESS_FAIL"; record["promotionEligible"] = false
                Self.classifyEnvironment(record); try record.save()
                try? await ledger.stop(phase: "failed:targetDiscovery"); throw error
            }
        }
        record["scopeSource"] = task.allowedFiles != nil ? "taskManifest" : (packageScope ? "package" : "contextSelector")
        record["selectedFiles"] = Array(Set(scope.editable + scope.readOnly + selection.tests + task.appendOnly)).sorted()
        record["contextFileCount"] = Set(scope.editable + scope.readOnly + selection.tests).count
        record["contextBytes"] = Set(scope.editable + scope.readOnly + selection.tests).reduce(0) { $0 + (sources[$1]?.utf8.count ?? 0) }
        let discoveryEntries = targetCandidates.filter { candidate in
            scope.readOnly.contains(candidate.file) && !selection.entries.contains(where: { $0.path == candidate.file })
        }.map { ContextSelector.Entry(path: $0.file, role: .evidence,
            reasons: ["\($0.evidenceType): \($0.reason)", "matched clause \($0.clauseID)"],
            relation: $0.evidenceType, score: $0.score) }
        record["contextEntries"] = BatchProposalStage.encode(selection.entries + discoveryEntries, editable: Set(scope.editable))
        record["targetCandidates"] = BatchTargetDiscoveryStage.encode(targetCandidates)
        record["permittedFiles"] = scope.editable; record["readOnlyEvidence"] = scope.readOnly; try record.save()
        let contract = try await RepairAcceptanceContract.capture(root: root, paths: task.protectedFiles)
        try JSONEncoder().encode(contract).write(to: output.appendingPathComponent("acceptance-contract.json"), options: .atomic)
        let protected = Set(task.protectedFiles)
        // This path never invokes the unrestricted trusted-project validator.
        let isolated = IsolatedPackageExecution(candidate: candidate, root: root, taskID: key,
            protectedPaths: task.protectedFiles, stable: candidate) // candidate is the repo itself; its grandparent is $HOME, whose whole tree must never be snapshotted (2026-12-15 false failed:compile)
        let isolation = output.appendingPathComponent("isolation")
        let route = KernelRoutingPolicy.decide(work: .deterministic, localCompatible: false,
            subscriptionDispatchVerified: false, solAvailable: false, astraAvailable: false)
        guard route.route == .tools else { throw Failure.scope }
        // Objective Clause Segmentation: preserve every information unit of the objective.
        record["objectiveClauses"] = clauses.map { ["id": $0.clauseID, "text": $0.exactSourceText, "range": $0.sourceRange,
            "type": $0.clauseType.rawValue, "features": $0.features, "mandatory": $0.mandatoryCandidate] as [String: Any] }
        record["objectiveClauseCount"] = clauses.count
        record["mandatoryClauseCount"] = clauses.filter(\.mandatoryCandidate).count
        record["clauseReplanCount"] = 0; record["extractionFailure"] = false
        try await ledger.end("context")
        // 2026-12-26 (監督 instruction): the attempt loop's recovery/replan state, bundled into one
        // struct now that label/fail take explicit value parameters instead of capturing it (see
        // TaskOrchestrator+Task.swift and docs/ARCHITECTURE.md for why that order matters — the
        // previous, reverted attempt at this same struct crashed with a Swift exclusivity violation
        // because label/fail captured the whole aggregate while a field of it was separately under
        // `inout` access across `await`). Fields and behavior are unchanged from the separate locals
        // this replaced.
        struct RecoveryState {
            var budget = RequirementCoverage.Budget()
            var promotionUsed = false
            var feedback: String?
            var previousDiff: String?
            var previousProposals: [FileChangeProposal]?
            var previousPlan: RequirementCoveragePlan?
            var runtimeFeedback: String?
            var runtimePlan: RequirementCoveragePlan?
            var verificationFailures = 0
        }
        var state = RecoveryState()

        // Attempt 3 is reachable only through the repeated-replan recovery below, and
        // attempt 4 only through the second-verification-failure follow-up; every other
        // failure path breaks out earlier. Recoveries are single-use budget items.
        attempts: for attempt in 1...Self.maximumAttempts {
            let dir = output.appendingPathComponent("attempt-\(attempt)")
            record["attempt"] = attempt; record["phase"] = "planning"; try record.save()
            try await ledger.begin("plan")
            let plan: RequirementCoveragePlan
            do {
                if let runtimePlan = state.runtimePlan { plan = runtimePlan } else {
                plan = try await BatchCoverageStage.plan(directory: dir, feedback: state.feedback, objective: task.objective,
                    model: model, scope: &scope, sources: &sources, root: root, protected: protected, budget: &state.budget,
                    promotionUsed: &state.promotionUsed, record: record, clauses: clauses, targetCandidates: targetCandidates, tests: tests)
                }
            } catch {
                if case BatchCoverageStage.Stop.objectiveClauseUncovered = error {
                    record["failureClass"] = "REQUIREMENT_EXTRACTION_FAIL (OBJECTIVE_CLAUSE_UNCOVERED)"
                } else if case BatchCoverageStage.Stop.targetCoverageFail = error {
                    record["failureClass"] = "TARGET_COVERAGE_FAIL"
                } else { record["failureClass"] = "Coverage plan (\(error))" }
                Self.label(attempt, repaired: false, pass: false, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                try Self.fail("plan", error, budget: state.budget, record: record); break attempts
            }
            try await ledger.end("plan")
            record["phase"] = "proposing"; try record.save()
            try await ledger.begin("propose")
            let proposals: [FileChangeProposal]
            do {
                proposals = try await BatchProposalStage.propose(directory: dir, plan: plan, objective: task.objective,
                    model: model, scope: &scope, sources: sources, protected: protected, appendOnly: task.appendOnly,
                    maxEdits: task.maxEdits, maxLines: task.maxLines, root: root, editor: editor, budget: &state.budget, record: record,
                    runtimeFeedback: state.runtimeFeedback, outputTokens: min(max(task.proposalOutputTokens ?? 2048, 512), 8192),
                    feedback: state.feedback)
                guard Set(task.appendOnly).isSubset(of: Set(proposals.map(\.relativePath))) else { throw Failure.testDiff }
            } catch {
                record["failureClass"] = "ACI / Context (proposal rejected)"
                Self.label(attempt, repaired: false, pass: false, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                try Self.fail("proposal", error, budget: state.budget, record: record); break attempts
            }
            // A replan that reproduces the rejected change is not applied or re-tested. Once, the
            // repetition itself is handed back as an observation and the model re-derives with a
            // different approach (2026-12-15 s-12); a second repetition ends the task.
            // Near-duplicates count too (2026-12-18 chappy review): the same logic resubmitted
            // with cosmetic edits, or under a reworded but substantively identical plan, is the
            // same attempt. Similarity is recorded either way so the stop is auditable.
            let exactRepeat = state.previousDiff != nil && RuntimeRepair.fingerprint(proposals) == state.previousDiff
            let changeSimilarity = state.previousProposals.map { RuntimeRepair.changeSimilarity(proposals, $0) }
            let planSimilarity = state.previousPlan.map { RequirementCoverage.planSimilarity(plan, $0) }
            if state.previousProposals != nil {
                record.append("replanSimilarities", ["attempt": attempt,
                    "changeSimilarity": changeSimilarity ?? -1, "planSimilarity": planSimilarity ?? -1,
                    "exactRepeat": exactRepeat] as [String: Any]); try record.save()
            }
            let nearRepeat = state.previousProposals.map { RuntimeRepair.isNearDuplicate(proposals, $0) } ?? false
            // Plan similarity alone never blocks: a substantively identical plan can still
            // carry a genuine small fix (2026-12-19 s-117 remeasure: plan 0.92 / change 0.98
            // blocked attempt 2 and the task died on execution budget). It is recorded above
            // and named in the observation when the change itself is a repeat.
            if exactRepeat || nearRepeat {
                if attempt == 2, state.budget.consume(.repeatedReplan) {
                    record.append("recoveryActions", "repeatedReplan"); try record.save()
                    let observation = "Your replan reproduced the rejected change"
                        + (exactRepeat ? " exactly" : " in substance (change similarity "
                            + String(format: "%.2f", changeSimilarity ?? 0) + ", plan similarity "
                            + String(format: "%.2f", planSimilarity ?? 0) + ")")
                        + ", so it was not applied. Do not resubmit the same change or the same plan in new "
                        + "words. Re-derive it from the objective: for every requirement, walk its example "
                        + "through your planned change step by step, find where the result would differ, and "
                        + "change the approach there — which inputs are included/excluded, ordering or "
                        + "tie-breaking, a boundary, invalid/empty handling, or representation units. State "
                        + "in the plan which dimension changed."
                    state.feedback = [state.feedback, state.runtimeFeedback, observation].compactMap { $0 }.joined(separator: "\n")
                    state.runtimeFeedback = nil; state.runtimePlan = nil
                    try await ledger.end("propose", succeeded: false)
                    continue attempts
                }
                record["failureClass"] = "Repeated failure (replan reproduced the previous proposal)"
                Self.label(attempt, repaired: false, pass: false, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                try Self.fail("replanRepeated", Failure.scope, budget: state.budget, record: record); break attempts
            }
            try await ledger.end("propose")
            var attemptRecord: [String: Any] = ["attempt": attempt,
                "proposal": BatchProposalStage.savedResponse(in: dir.appendingPathComponent("proposal-escalated"))
                    ?? BatchProposalStage.savedResponse(in: dir.appendingPathComponent("proposal")) ?? "",
                "editOrder": proposals.map(\.relativePath), "editable": scope.editable, "readOnly": scope.readOnly,
                "scopeViolations": proposals.map(\.relativePath).filter { !scope.editable.contains($0) },
                "changedLines": proposals.map { ["file": $0.relativePath, "added": $0.summary.addedLineCount,
                                                 "removed": $0.summary.removedLineCount] as [String: Any] }]
            let tx = RecoverableFileBatch(directory: dir.appendingPathComponent("transaction"))
            let repairTx = RecoverableFileBatch(directory: dir.appendingPathComponent("transaction-repair"))
            let repairState = dir.appendingPathComponent("transaction-repair/transaction.json")
            try await ledger.begin("apply")
            try await tx.prepare(root: root, proposals: proposals, allowed: Set(scope.editable), protected: protected)
            record["phase"] = "applying"; try record.save()
            do {
                let applied = try await tx.run(root: root, direction: .resume)
                attemptRecord["partialApply"] = !applied.files.allSatisfy { $0.status == "applied" }
                try await ledger.end("apply")
            } catch {
                // A later file failing after an earlier one applied is never success.
                let observed = try? await tx.inspect(root: root)
                let before = observed?.files.filter { $0.status == "applied" }.map(\.path) ?? []
                attemptRecord["appliedBeforeFailure"] = before
                attemptRecord["partialApply"] = !before.isEmpty && before.count < (observed?.files.count ?? 0)
                record.append("attempts", attemptRecord)
                Self.label(attempt, repaired: false, pass: false, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                let reverted = try? await tx.run(root: root, direction: .rollback)
                try Self.fail("apply", error, rollback: reverted.map { $0.files.allSatisfy { $0.status == "unapplied" } ? "PASS" : "INCOMPLETE" } ?? "FAILED", budget: state.budget, record: record)
                break attempts
            }
            var repaired = false
            var changed = proposals
            do {
                try await ledger.begin("build")
                if let failure = try await BatchCompilerRepair.compile(isolated, evidence: isolation, root: root) {
                    // A first proposal that does not compile is a first-pass failure even if repair succeeds.
                    if attempt == 1 { record["modelFirstPass"] = "MODEL_FIRST_PASS_FAIL" }
                    attemptRecord["firstCompile"] = "FAIL"; attemptRecord["firstDiagnostics"] = BatchCompilerRepair.encode(failure.diagnostics)
                    attemptRecord["firstFailureClass"] = failure.failureClass.rawValue
                    let eligibility = CompilerRepair.eligibility(failure.diagnostics, permitted: Set(scope.editable),
                        protected: protected, readOnly: Set(scope.readOnly))
                    attemptRecord["repairEligibility"] = eligibility.rawValue
                    if eligibility == .readOnlyEvidenceDiagnostic {
                        record["failureClass"] = "Context / target selection / task design (read-only evidence must change)"
                    }
                    guard eligibility == .repairable else { throw BatchCompilerRepair.Stop.notRepairable(eligibility.rawValue) }
                    guard state.budget.consume(attempt == 1 ? .compilerRepair : .replanCompilerRepair) else { throw BatchCompilerRepair.Stop.notRepairable("recoveryBudgetExhausted") }
                    record.append("recoveryActions", "compilerRepair(attempt \(attempt))"); repaired = true; try record.save()
                    let repair = try await BatchCompilerRepair.attempt(root: root, output: dir, model: model,
                        objective: task.objective, firstPass: proposals, failure: failure, permitted: scope.editable,
                        protected: protected, maxEdits: task.maxEdits, maxLines: task.maxLines, editor: editor, transaction: repairTx,
                        budget: &state.budget, record: record)
                    record.increment("modelProposalCount")
                    changed += repair
                    attemptRecord["repairProposal"] = BatchProposalStage.savedResponse(in: dir.appendingPathComponent("repair-proposal")) ?? ""
                    if let again = try await BatchCompilerRepair.compile(isolated, evidence: isolation, root: root) {
                        attemptRecord["repairCompile"] = "FAIL"; attemptRecord["repairDiagnostics"] = BatchCompilerRepair.encode(again.diagnostics)
                        attemptRecord["sameFailureClassRecurred"] = again.failureClass == failure.failureClass
                        changed += try await BatchCompilerRepair.followUps(after: again, isolated: isolated, evidence: isolation, root: root, output: dir, model: model, objective: task.objective, earlier: changed, permitted: scope.editable, protected: protected, maxEdits: task.maxEdits, maxLines: task.maxLines, editor: editor, budget: &state.budget, record: record,
                            history: [CompilerRepair.attemptSummary(proposals: repair, diagnostics: again.diagnostics)])
                    }
                    attemptRecord["repairCompile"] = "PASS"
                } else { attemptRecord["firstCompile"] = "PASS" }
                attemptRecord["isolatedBuild"] = "PASS"; try record.save()
                try await ledger.end("build"); try await ledger.begin("test")
                switch try await BatchCompilerRepair.test(isolated, evidence: isolation) {
                case .passed:
                    changed += try await BatchLeftoverStage.followUp(root: root, directory: dir, model: model,
                        objective: task.objective, changed: changed, permitted: scope.editable, protected: protected,
                        maxEdits: task.maxEdits, maxLines: task.maxLines, editor: editor, isolated: isolated,
                        evidence: isolation, budget: &state.budget, record: record)
                    changed += try await BatchPitfallStage.afterCallers(root: root, directory: dir, model: model,
                        objective: task.objective, changed: changed, permitted: scope.editable, protected: protected,
                        maxEdits: task.maxEdits, maxLines: task.maxLines, editor: editor, isolated: isolated,
                        evidence: isolation, budget: &state.budget, record: record)
                    var visibleTests: [String: String] = [:]
                    for path in task.protectedFiles where path.hasSuffix(".swift") && path.split(separator: "/").contains("Tests") {
                        visibleTests[path] = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
                    }
                    let risky = !(task.gatedChecks ?? false) || !RiskSignals.reasons(repaired: attempt > 1 || !state.budget.used.isEmpty,
                        mandatoryClauses: record["mandatoryClauseCount"] as? Int, objective: task.objective).isEmpty
                    // Examiner activation-value measurement (2026-12-19): a fixed, deterministic fraction of the
                    // gate-skipped group still runs the examiner for measurement only (LowRiskSampling), so the
                    // gate's own miss rate can eventually be counted instead of assumed from its past hit rate.
                    let sampledForMeasurement = !risky && (task.examinerCheck ?? false)
                        && LowRiskSampling.included(taskID: task.taskID ?? "", rate: task.lowRiskSampleRate ?? 0)
                    if !risky {
                        record["gatedChecks"] = sampledForMeasurement ? "skipped (no risk signal) — sampled for measurement" : "skipped (no risk signal)"
                    }
                    if sampledForMeasurement {
                        try await BatchExaminerStage.measureOnly(candidate: candidate, root: root, directory: dir,
                            model: model, objective: task.objective, originals: sourcesAtStart.filter { production.contains($0.key) },
                            visibleTests: visibleTests, permitted: scope.editable, record: record)
                    }
                    // A recorded plan-contract gap (a stated boundary the plan's examples
                    // never exercised) is a measured false-success risk on its own:
                    // run the examiner even when the manifest did not ask for it
                    // (2026-12-17 s-53 survived three boundary re-asks semantically).
                    if ((task.examinerCheck ?? false) || record["planContractGaps"] != nil) && risky {
                        changed += try await BatchExaminerStage.followUp(candidate: candidate, root: root, directory: dir,
                            model: model, objective: task.objective, originals: sourcesAtStart.filter { production.contains($0.key) }, visibleTests: visibleTests,
                            permitted: scope.editable, protected: protected, maxEdits: task.maxEdits, maxLines: task.maxLines,
                            editor: editor, isolated: isolated, evidence: isolation, budget: &state.budget, record: record,
                            reverificationEnabled: task.reverificationCheck ?? true)
                    }
                    if (task.exampleCheck ?? false) && risky {
                        await ExampleCheckStage.run(candidate: candidate, root: root, directory: dir, model: model,
                            objective: task.objective, originals: sourcesAtStart.filter { production.contains($0.key) },
                            visibleTests: visibleTests, permitted: scope.editable, record: record)
                    }
                    let current = try await RepairAcceptanceContract.capture(root: root, paths: task.protectedFiles)
                    guard current.protectedFiles == contract.protectedFiles else { throw RepairAcceptanceError.protectedFilesChanged }
                    try await ledger.end("test"); try await ledger.begin("requirementGate")
                    // Execution evidence gate, explicit (2026-12-17 integrated order): the
                    // result rests on these measured facts — isolated build, isolated
                    // tests, protected files unchanged — plus any recorded gate
                    // relaxations, never on the plan's self-report alone.
                    record["executionEvidence"] = ["build": "PASS", "tests": "PASS",
                        "protectedFilesUnchanged": true, "attempt": attempt,
                        "gateRelaxations": record["gateRelaxations"] ?? [Any](),
                        "recoveryActions": record["recoveryActions"] ?? [Any]()] as [String: Any]
                    attemptRecord["verification"] = "PASS"; record.append("attempts", attemptRecord)
                    Self.label(attempt, repaired: repaired, pass: true, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                    // Any recovery action means the result was recovered, never a first-pass success.
                    // Tests passing never finalizes: the independent Requirement Gate decides (BatchRequirementGate).
                    try BatchRequirementGate.open(record: record, output: output, key: key, objective: task.objective, clauses: clauses,
                        plan: plan, proposals: changed, protected: protected, builderModel: model,
                        testsPassedResult: state.budget.used.isEmpty ? "HARNESS_PASS" : "HARNESS_RECOVERED_SUCCESS")
                    record["modelResult"] = CanaryAcceptanceDecision.modelResult(testsPassed: true, independentSpecificationPassed: nil)
                    record["promotionEligible"] = false
                    record["focusedTests"] = "isolated SwiftPM PASS"; record["recoveryBudgetUsed"] = state.budget.used.map(\.rawValue)
                    try record.save(); try await ledger.end("requirementGate"); break attempts
                case .verificationFailed(let verdict):
                    try await ledger.end("test", succeeded: false)
                    attemptRecord["verificationFailureClass"] = verdict.kind.rawValue
                    attemptRecord["verification"] = "FAIL (requirements not met; details withheld from model)"
                    record.append("attempts", attemptRecord)
                    Self.label(attempt, repaired: repaired, pass: false, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                    let rolled = await Self.rollback(tx, repairTx, repairState, root: root)
                    guard rolled == "PASS" else {
                        try Self.fail("verification", Failure.scope, rollback: rolled, budget: state.budget, record: record); break attempts
                    }
                    Self.noteRollback(record, rolled)
                    state.verificationFailures += 1
                    if verdict.runtimeRepairEligible && state.verificationFailures == 1 && state.budget.consume(.runtimeRepair) {
                        state.runtimePlan = plan
                        state.runtimeFeedback = RuntimeRepair.feedback(verdict: verdict, diff: CompilerRepair.renderDiff(changed))
                        state.previousDiff = RuntimeRepair.fingerprint(proposals); state.previousProposals = proposals; state.previousPlan = plan
                        record.append("recoveryActions", "runtimeRepair"); try record.save()
                        continue attempts
                    }
                    if verdict.kind == .assertion, state.verificationFailures == 1, state.budget.consume(.requirementReplan) {
                        record.append("recoveryActions", "requirementReplan"); try record.save()
                        state.feedback = RequirementCoverage.verificationFeedback(previousPlan: plan, diff: CompilerRepair.renderDiff(changed))
                        state.previousDiff = RuntimeRepair.fingerprint(proposals); state.previousProposals = proposals; state.previousPlan = plan
                        continue attempts
                    }
                    // Second verification failure earns one further attempt with boundary
                    // enumeration as new information (2026-12-17 diagnosis: s-30/s-80 were
                    // solvable raw; stopping at attempt 2 was the gate, not the model).
                    // Keyed to the failure count, not the attempt number: when an earlier
                    // attempt was spent on a repeated replan, the second failure lands on
                    // attempt 3 and must not lose the follow-up (2026-12-17 s-37).
                    // Still abstract: no test names, assertions or expected values.
                    guard verdict.kind == .assertion, state.verificationFailures == 2, state.budget.consume(.verificationFollowUp) else {
                        record["failureClass"] = "Verification (requirements not met)"
                        try Self.fail("verification", Failure.scope, rollback: rolled, budget: state.budget, record: record); break attempts
                    }
                    record.append("recoveryActions", "verificationFollowUp"); try record.save()
                    state.feedback = RequirementCoverage.verificationFeedback(previousPlan: plan, diff: CompilerRepair.renderDiff(changed))
                        + " Before editing, enumerate for every requirement the boundary cases the objective "
                        + "states (just below, exactly at, and just above each bound; "
                        + "leading/trailing/empty/maximum/minimum positions), "
                        + "walk each case through your planned change, and fix every case whose result would differ."
                    state.previousDiff = RuntimeRepair.fingerprint(proposals); state.previousProposals = proposals; state.previousPlan = plan
                    state.runtimeFeedback = nil; state.runtimePlan = nil
                    continue attempts
                }
            } catch {
                record.append("attempts", attemptRecord)
                Self.label(attempt, repaired: repaired, pass: false, budget: state.budget, runtimeFeedback: state.runtimeFeedback, record: record)
                let rolled = await Self.rollback(tx, repairTx, repairState, root: root)
                // After a passing build, an exception comes from the test run itself (timeout / interruption).
                let testStage = attemptRecord["isolatedBuild"] as? String == "PASS"
                record["failureClass"] = record["failureClass"] ?? (testStage ? "Test execution did not finish (timeout or interruption)" : "Compile")
                try Self.fail(testStage ? "testExecution" : "compile", error, rollback: rolled, budget: state.budget, record: record); break attempts
            }
        }
        record["modelUsage"] = InferenceEnvironment.shared.usage; try record.save()
        try await ledger.stop(phase: record["phase"] as? String ?? "failed:unknown")
        print("Canary \(key): \(record["modelResult"] ?? "") / Harness \(record["harnessResult"] ?? ""). \(result.path)")
    }
}

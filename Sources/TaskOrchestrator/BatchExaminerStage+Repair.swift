import Foundation
import HarnessCore
import HarnessExecution

/// The builder's fix after a confirmed examiner finding (split out of BatchExaminerStage.swift, 2026-10-18).
/// Structured diagnosis pipeline (2026-12-18, chappy review): the measured finding reaches the builder in
/// structured form, the builder states CAUSE/LOCATION/FIX_PLAN/RECHECK before editing, a resubmitted
/// same change is rejected without being applied, and every round (diagnosis, files, similarity to the
/// previous fix, observed value after) is recorded so round 2 is judged against round 1.
extension BatchExaminerStage {
    /// Up to three fixes by the builder, which may decline. A fix is kept only if it builds, the package's
    /// tests pass, the confirmed examiner tests now pass and those that passed before it still do; otherwise
    /// every examiner fix is rolled back and the tested state stands.
    static func repair(_ finding: Finding, root: URL, directory: URL, model: String, objective: String, permitted: [String],
                       protected: Set<String>, maxEdits: Int, maxLines: Int, editor: RecordedProjectFileEditor,
                       isolated: IsolatedPackageExecution, evidence: URL, budget: inout RequirementCoverage.Budget,
                       record: BatchRunRecord, cycle: Int = 1) async throws -> [FileChangeProposal] {
        let (confirmed, verdicts, examples) = (finding.confirmed, finding.verdicts, finding.examples)
        var rounds: [[String: Any]] = []
        func note(_ values: [String: Any]) throws {
            var values = values; values["repairRounds"] = rounds
            record["examinerCheck"] = values; try record.save()
        }
        let files = permitted.filter { $0.hasPrefix("Sources/") && !protected.contains($0) }
        var feedback = finding.feedback, applied: [RecoverableFileBatch] = [], accepted: [FileChangeProposal] = []
        var outcome = "", previousProposals: [FileChangeProposal]?, previousAttempts: [String] = []
        // Partial adoption (chappy review 2026-12-20 (c)3/(d)3): when confirmed has more than
        // one test and 3 rounds end with SOME resolved and some not, the default below is still
        // "roll back everything" unless the still-failing test(s) and the resolved test(s) are
        // shown independent first. Tracks the last round's stillFailing so that check can run
        // once after the loop, instead of guessing mid-loop.
        var lastStillFailing = confirmed, lastKeptPassing = false
        // Hunk-level partial adoption (below, after the round loop): the proposals of whichever round
        // last reached the examiner recheck, so a subset of its hunks can be tried without needing the
        // earlier rounds (if any) to be reconsidered. Each proposal already carries its own pre-round
        // `originalContent`.
        var lastProposals: [FileChangeProposal]?
        func rollbackAll() async throws { for t in applied.reversed() { _ = try await t.run(root: root, direction: .rollback) } }
        for round in 1...3 {
            let suffix = (cycle == 1 ? "" : "-c\(cycle)") + (round == 1 ? "" : "-\(round)")
            // Diagnose before fixing, in fixed fields (b5-04 free-text diagnosis helped once;
            // unstructured, it could not be checked against the next round).
            var diagnosis: [String: String] = [:]
            do {
                let current = try files.reduce(into: [String: String]()) { $0[$1] = try String(contentsOf: root.appendingPathComponent($1), encoding: .utf8) }
                // Repair-regression-rate measurement (2026-12-19, chappy review (b)/(e): the
                // full repair history, not just the final recoveryActions flag, is what an
                // audit needs): the file state right before THIS round, for every round, so an
                // offline audit can later rebuild any round with the task's held-out holdout
                // tests and ask the counterfactual the production harness never can here (it
                // must not see holdout tests itself): would this round's fix have turned a
                // real PASS into a FAIL, or a real FAIL into a PASS?
                try? JSONSerialization.data(withJSONObject: current, options: [.sortedKeys])
                    .write(to: directory.appendingPathComponent("examiner-repair-prerepair\(suffix).json"), options: .atomic)
                let map = String(decoding: try JSONSerialization.data(withJSONObject: current, options: [.sortedKeys]), as: UTF8.self)
                let head = feedback.components(separatedBy: "\n\nIf the request asks")[0]
                    .components(separatedBy: "\n\nFind the actual cause")[0]
                diagnosis = try await diagnoseOnce(objective: objective, feedbackHead: head,
                    previousAttempts: previousAttempts, map: map, model: model, outputTokens: 700)
            } catch { diagnosis = [:] }
            let diagnosisText = ExaminerRepairDiagnosis.fields.compactMap { field in
                diagnosis[field].map { "\(field): \($0)" }
            }.joined(separator: "\n")
            let fixFeedback = diagnosisText.isEmpty ? feedback
                : feedback + "\n\nDiagnosis of the cause (stated before editing; implement this fix plan, "
                    + "and if the code contradicts it, follow the code and the structured finding):\n" + diagnosisText
            record.increment("modelProposalCount")
            // One anchor-diagnostic retry (2026-12-19 s-122 remeasure): the examiner had
            // confirmed the bug and the diagnosis was stated, but the fix proposal was
            // rejected for an ambiguous anchor and the whole repair rolled back. The
            // proposal stage already re-proposes once with deterministic match counts;
            // the examiner repair now does the same instead of declining.
            var proposals: [FileChangeProposal]?, anchorNote = ""
            for proposalAttempt in 0...1 {
                let proposalDir = directory.appendingPathComponent(
                    "examiner-proposal" + suffix + (proposalAttempt == 0 ? "" : "-anchor"))
                do {
                    proposals = try await RecordedBatchProposal(directory: proposalDir).prepare(
                        root: root, files: files, objective: objective, model: model, protected: protected, appendOnly: [],
                        maxEdits: maxEdits, maxLines: maxLines, editor: editor) { [fixFeedback, anchorNote] current in
                        let map = String(decoding: try JSONSerialization.data(withJSONObject: current, options: [.sortedKeys]), as: UTF8.self)
                        let prompt = """
                        \(objective)
                        \(fixFeedback)
                        \(anchorNote)
                        Return JSON only: {"edits":[{"operation":"replace_exact","file":"relative path","expected_old_text":"exact source anchor","new_text":"replacement"}]}.
                        Each expected_old_text must occur exactly once in its file. Preserve indentation. No tools.
                        EDITABLE: \(map)
                        """
                        return try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                            messages: SharedContextMessages.messages(for: prompt), maximumOutputTokens: 2048, structuredOutput: .structuredEditBatch))
                    }
                    break
                } catch {
                    guard proposalAttempt == 0, case StructuredEditError.ambiguousAnchor = error,
                          let batch = BatchProposalStage.savedBatch(in: proposalDir) else {
                        rounds.append(["round": round, "diagnosis": diagnosis, "outcome": "declinedOrUnusable"])
                        outcome = "builderDeclinedOrUnusable round \(round) (\(error))"; break
                    }
                    let current = (try? files.reduce(into: [String: String]()) {
                        $0[$1] = try String(contentsOf: root.appendingPathComponent($1), encoding: .utf8)
                    }) ?? [:]
                    let report = batch.anchorReport(originals: current)
                    anchorNote = "Your previous edits were rejected because an anchor did not occur exactly once:\n"
                        + report.joined(separator: "\n") + "\nReturn the complete corrected edit list."
                    record.append("recoveryActions", "examinerAnchorRepair")
                    record["examinerAnchorRepair"] = report; try record.save()
                }
            }
            guard let proposals else { break }
            // The diff itself, alongside the pre-round snapshot already written above (chappy
            // review 2026-12-20 (e)4: a snapshot of the state BEFORE a round is not the same as
            // recording what that round actually changed — both are needed to reconstruct a
            // round's pre-state, post-state and diff together, regardless of what the round's
            // outcome ends up being below).
            try? JSONSerialization.data(withJSONObject: proposals.map { ["path": $0.relativePath,
                "originalContent": $0.originalContent, "proposedContent": $0.proposedContent] }, options: [.sortedKeys])
                .write(to: directory.appendingPathComponent("examiner-repair-diff\(suffix).json"), options: .atomic)
            // Same-fix rejection: resubmitting the previous round's change (modulo comments
            // or whitespace) after it already failed is not a new attempt. It is not applied;
            // the repetition itself becomes the next round's feedback.
            if let previousProposals, RuntimeRepair.isNearDuplicate(proposals, previousProposals) {
                let similarity = RuntimeRepair.changeSimilarity(proposals, previousProposals)
                rounds.append(["round": round, "diagnosis": diagnosis, "files": proposals.map(\.relativePath),
                               "similarityToPrevious": similarity, "outcome": "sameFixRejected"])
                try note(["outcome": "sameFixRejected round \(round)", "confirmed": confirmed,
                          "verdicts": verdicts, "examples": examples])
                outcome = "rolledBack round \(round) (same fix resubmitted)"
                previousAttempts.append(ExaminerRepairDiagnosis.attemptSummary(
                    round: round, diagnosis: diagnosis, files: proposals.map(\.relativePath),
                    stillFailing: confirmed, observedAfter: ["unchanged — same change resubmitted, not applied"]))
                feedback = "Your fix resubmitted the previous round's change (similarity "
                    + String(format: "%.2f", similarity) + "), which already failed, so it was not applied.\n"
                    + finding.feedback
                    + "\n\nFind a different mechanism: state why the previous change left the observed value "
                    + "wrong, then change that mechanism. If the test expects something the request does not "
                    + "ask for, return {\"edits\":[]}."
                continue
            }
            let similarity = previousProposals.map { RuntimeRepair.changeSimilarity(proposals, $0) }
            previousProposals = proposals
            let transaction = RecoverableFileBatch(directory: directory.appendingPathComponent("transaction-examiner" + suffix))
            try await transaction.prepare(root: root, proposals: proposals, allowed: Set(files), protected: protected)
            _ = try await transaction.run(root: root, direction: .resume)
            applied.append(transaction)
            // A fix that breaks the build or the previously passing package tests
            // is one failed round, not the end of repair (batch 11 s-131: round 1
            // chased a wrong examiner expectation, broke visible tests, and the
            // remaining rounds never ran). Roll back only this round, hand the
            // observation to the next round, and keep the tested state intact.
            if let compileFailure = try await BatchCompilerRepair.compile(isolated, evidence: evidence, root: root) {
                rounds.append(["round": round, "diagnosis": diagnosis, "files": proposals.map(\.relativePath),
                               "similarityToPrevious": similarity ?? -1, "outcome": "doesNotCompile",
                               "observedAfter": compileFailure.diagnostics.prefix(4).map { "\($0.path):\($0.line): \($0.message)" }])
                outcome = "rolledBack round \(round) (does not compile)"
                _ = try await transaction.run(root: root, direction: .rollback)
                applied.removeAll { $0 === transaction }
                previousAttempts.append(ExaminerRepairDiagnosis.attemptSummary(
                    round: round, diagnosis: diagnosis, files: proposals.map(\.relativePath),
                    stillFailing: confirmed,
                    observedAfter: compileFailure.diagnostics.prefix(4).map { "compile error \($0.path):\($0.line): \($0.message)" }))
                let hints = CompilerRepair.idiomHints(diagnostics: compileFailure.diagnostics)
                feedback = "Your previous fix did not compile and was rolled back. Compiler errors:\n"
                    + compileFailure.diagnostics.prefix(8).map { "\($0.path):\($0.line):\($0.column): \($0.message)" }.joined(separator: "\n")
                    + (hints.isEmpty ? "" : "\nSwift facts for these errors:\n" + hints.map { "- " + $0 }.joined(separator: "\n"))
                    + "\n\n" + finding.feedback
                    + "\n\nPrevious attempts:\n" + previousAttempts.joined(separator: "\n")
                    + "\n\nFix the reviewer's finding with code that compiles. If the test expects something the request does not ask for, return {\"edits\":[]}."
                continue
            }
            guard case .passed = try await BatchCompilerRepair.test(isolated, evidence: evidence) else {
                rounds.append(["round": round, "diagnosis": diagnosis, "files": proposals.map(\.relativePath),
                               "similarityToPrevious": similarity ?? -1, "outcome": "testsFail"])
                outcome = "rolledBack round \(round) (tests fail)"
                _ = try await transaction.run(root: root, direction: .rollback)
                applied.removeAll { $0 === transaction }
                previousAttempts.append(ExaminerRepairDiagnosis.attemptSummary(
                    round: round, diagnosis: diagnosis, files: proposals.map(\.relativePath),
                    stillFailing: confirmed,
                    observedAfter: ["existing package tests that passed before the fix now fail"]))
                feedback = "Your previous fix broke existing package tests that passed before it, so it was rolled back. "
                    + "The reviewer's finding still stands, but the fix must keep every previously passing behaviour. "
                    + "In particular, re-check whether the reviewer's expected value actually follows from the request; "
                    + "do not change correct behaviour to match a wrong expectation.\n\n" + finding.feedback
                    + "\n\nPrevious attempts:\n" + previousAttempts.joined(separator: "\n")
                    + "\n\nFind a fix that satisfies both. If the test expects something the request does not ask for, return {\"edits\":[]}."
                continue
            }
            accepted += proposals
            let recheck = try await runExam(finding.tests, candidate: finding.candidate, root: root, target: finding.target,
                visibleTests: finding.visibleTests, evidence: directory.appendingPathComponent("examiner-recheck\(suffix)"))
            let stillFailing = confirmed.filter { name in
                !SecondCandidate.matches(#"✔ Test (examiner_\w+)\(\) passed"#, in: recheck).contains(name)
            }
            // The rest of the examiner file ran too: a fix that breaks what was right is not kept
            // (2026-12-23, Stage 4: 3 of 7 kept fixes had broken 8 passing tests in this very run,
            // which nobody read).
            let notPassing = brokenExaminerTests(finding.passing, in: recheck)
            // A confirmed test that still crashes leaves the others without a result; the fix did not break those.
            let broken = stillFailing.isEmpty ? notPassing : notPassing.filter { recheck.contains("✘ Test \($0)()") }
            (lastStillFailing, lastKeptPassing, lastProposals) = (stillFailing, notPassing.isEmpty, proposals)
            let observedAfter = (stillFailing + broken).flatMap { name in
                expectationFailures(of: name, in: recheck).map { "\(name): expected \($0.expected), observed \($0.actual)" }
            }
            rounds.append(["round": round, "diagnosis": diagnosis, "files": proposals.map(\.relativePath),
                           "similarityToPrevious": similarity ?? -1,
                           "outcome": !stillFailing.isEmpty ? "examinerTestsStillFail" : broken.isEmpty ? "applied" : "examinerTestsBroken",
                           "stillFailing": stillFailing, "broken": broken, "observedAfter": observedAfter])
            if stillFailing.isEmpty, broken.isEmpty {
                _ = budget.consume(.examinerRepair)
                record.append("recoveryActions", "examinerRepair")
                try note(["outcome": "applied round \(round)", "confirmed": confirmed, "verdicts": verdicts, "examples": examples,
                          "files": accepted.map(\.relativePath), "preRepairEvidence": "examiner-repair-prerepair\(suffix).json"])
                return accepted
            }
            outcome = "rolledBack round \(round) (" + (stillFailing.isEmpty
                ? "examiner tests that passed before no longer pass: \(broken.joined(separator: ", "))"
                : "examiner tests still fail: \(stillFailing.joined(separator: ", "))") + ")"
            previousAttempts.append(ExaminerRepairDiagnosis.attemptSummary(
                round: round, diagnosis: diagnosis, files: proposals.map(\.relativePath),
                stillFailing: stillFailing, observedAfter: observedAfter, broken: broken))
            let details = { (names: [String]) in
                names.map { testBody($0, in: finding.tests) + "\n" + failureDetail($0, in: recheck) }.joined(separator: "\n\n")
            }
            let crash = reachedEnd(recheck) ? nil : recheck.components(separatedBy: "\n").first { $0.contains("Fatal error") }
            let brokenDetails = "tests that passed before it and no longer pass"
                + (broken.count > 3 ? " (3 of \(broken.count))" : "") + ":\n" + details(Array(broken.prefix(3)))
                + (crash.map { "\nThe test run crashed: " + $0 } ?? "")
            feedback = (stillFailing.isEmpty
                ? "Your previous fix made the reviewer's test pass, but it broke " + brokenDetails
                    + "\n\nKeep the reviewer's test passing and restore the behaviour these tests check."
                : "Your previous fix did not make the reviewer's test pass. After it, the test still fails:\n"
                    + details(stillFailing) + (broken.isEmpty ? "" : "\n\nIt also broke " + brokenDetails)
                    + "\n\n" + ExaminerRepairDiagnosis.structuredBlock(
                        entries: finding.entries.filter { stillFailing.contains($0.test) },
                        invariantRules: finding.invariantRules.filter { stillFailing.contains($0.test) }))
                + "\n\nPrevious attempts:\n" + previousAttempts.joined(separator: "\n")
                + "\n\nFind the actual cause in the code and fix it. If the test expects something the request does not ask for, "
                + "return {\"edits\":[]}."
        }
        // Partial adoption (chappy review 2026-12-20 (c)3/(d)3): the default above is "any one
        // confirmed test still failing after 3 rounds rolls back everything" — including a
        // genuinely fixed, unrelated bug (s-171 v1 remeasure: a real crash fix was discarded
        // this way because an unrelated wrong expectation never cleared). Only resolved tests
        // whose own production files are completely disjoint from the still-failing test(s)'
        // files are kept; this is deliberately conservative (file-level, not a call-graph or
        // shared-state analysis — chappy's own caution that "not sharing a file" does not prove
        // independence) and is a safe no-op whenever everything lives in one file, which most of
        // this suite's tasks do. It only ever keeps accepted, never changes what gets rolled back.
        // Nothing is kept unless the last run also showed every examiner test that had passed still passing.
        let resolvedTests = Set(confirmed).subtracting(lastStillFailing)
        if !resolvedTests.isEmpty, !lastStillFailing.isEmpty, lastKeptPassing {
            let currentFiles = (try? files.reduce(into: [String: String]()) {
                $0[$1] = try String(contentsOf: root.appendingPathComponent($1), encoding: .utf8)
            }) ?? [:]
            let stillFailingFiles = Set(lastStillFailing.flatMap { filesLikelyRelevant(to: $0, in: finding.tests, candidateFiles: currentFiles) })
            let resolvedFiles = Set(resolvedTests.flatMap { filesLikelyRelevant(to: $0, in: finding.tests, candidateFiles: currentFiles) })
            if !stillFailingFiles.isEmpty, !resolvedFiles.isEmpty, stillFailingFiles.isDisjoint(with: resolvedFiles) {
                record.append("recoveryActions", "examinerRepairPartial")
                try note(["outcome": "partiallyApplied: \(resolvedTests.sorted().joined(separator: ", ")) kept, "
                          + "\(lastStillFailing.joined(separator: ", ")) declined (independent files)",
                          "confirmed": confirmed, "verdicts": verdicts, "examples": examples,
                          "resolvedTests": resolvedTests.sorted(), "declinedTests": lastStillFailing,
                          "files": accepted.map(\.relativePath)])
                return accepted
            }
        }
        // Hunk-level partial adoption (supervisor, 2026-12-26; see BatchExaminerStage+HunkRepair.swift):
        // the file-disjoint check above is a no-op whenever everything lives in one file, which is most
        // of this suite's tasks — Stage 4 found exactly this. Bisects the last round's own hunks instead
        // of the file as a whole.
        if let lastProposals,
           let result = try await adoptHunkSubset(lastProposals: lastProposals, confirmed: confirmed, verdicts: verdicts,
               examples: examples, accepted: accepted, finding: finding, root: root, directory: directory,
               isolated: isolated, evidence: evidence, budget: &budget, record: record, note: note) {
            return result
        }
        try await rollbackAll()
        try note(["outcome": outcome, "confirmed": confirmed, "verdicts": verdicts, "examples": examples])
        return []
    }

    /// One diagnosis attempt before a repair round edits anything: ask, parse, one bounded
    /// same-budget re-ask if the answer looks cut off, then discard (return `[:]`) rather than
    /// forward a still-unusable transcript into the builder prompt (chappy review 2026-12-20
    /// 14:06, s-171 round 2: an asymmetric retry budget could reproduce the same cutoff, and a
    /// half-finished transcript forwarded verbatim produced `builderDeclinedOrUnusable
    /// (invalidInstruction)`). Pulled out of `repair()`'s loop body (same behavior, same fixed
    /// `outputTokens: 700` there) so `outputTokens` can be driven directly and much smaller by
    /// `DiagnosisTruncationLiveScenario`, which needs to reproduce the exact truncation condition
    /// live and deterministically rather than wait for it to occur by chance at the production
    /// budget.
    static func diagnoseOnce(objective: String, feedbackHead: String, previousAttempts: [String],
                             map: String, model: String, outputTokens: Int) async throws -> [String: String] {
        let ask = ExaminerRepairDiagnosis.diagnosisAsk(objective: objective, feedbackHead: feedbackHead,
                                                       previousAttempts: previousAttempts, map: map)
        var answer = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
            messages: SharedContextMessages.messages(for: ask), maximumOutputTokens: outputTokens))
        var diagnosis = ExaminerRepairDiagnosis.parse(answer)
        // One bounded re-ask once the answer looks cut off, not only once it misformatted a
        // field; the re-ask gets at least as much budget as the first attempt, since a smaller
        // retry budget would just reproduce the same cutoff.
        if ExaminerRepairDiagnosis.needsRetry(diagnosis) {
            let missing = ExaminerRepairDiagnosis.missingFields(diagnosis)
            answer = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                messages: SharedContextMessages.messages(for: ask + "\n\nYour previous answer missed: "
                    + missing.joined(separator: ", ") + ". Answer again with exactly the four lines."),
                maximumOutputTokens: outputTokens))
            let reparsed = ExaminerRepairDiagnosis.parse(answer)
            if reparsed.count > diagnosis.count { diagnosis = reparsed }
        }
        return ExaminerRepairDiagnosis.isUsable(diagnosis) ? diagnosis : [:]
    }

    /// A conservative proxy for "which production file(s) this examiner test actually
    /// exercises": every file in `candidateFiles` that defines a function the test's body calls
    /// by name. Used only to decide whether a partial repair is safe to keep — never to decide
    /// scope for the builder's own edits. Deliberately coarse (file-level, not a true call-graph
    /// or shared-state analysis — chappy review 2026-12-20 (c)3: "同じ関数に触れていなくても
    /// ...影響する場合がある"); it only ever calls two tests independent when they call into
    /// completely different files, which is a safe no-op for a single-file task (nothing is ever
    /// disjoint from itself) and meaningful for this suite's multi-file ones.
    static func filesLikelyRelevant(to testName: String, in tests: String, candidateFiles: [String: String]) -> Set<String> {
        let body = testBody(testName, in: tests)
        let calledNames = Set(SecondCandidate.matches(#"\b([a-zA-Z_]\w*)\("#, in: body))
        var relevant: Set<String> = []
        for (path, content) in candidateFiles where calledNames.contains(where: { content.contains("func \($0)(") }) {
            relevant.insert(path)
        }
        return relevant
    }
}


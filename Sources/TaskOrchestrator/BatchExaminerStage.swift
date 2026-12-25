import Foundation
import HarnessCore
import HarnessExecution

/// Examiner check after the tests pass (plan 0005, false-success kind A "a stated condition implemented wrong").
/// An independent call writes scenario tests from the request, the package BEFORE the change (full source: existing rules,
/// constants, comments) and the declarations after it — never the new implementation. They run on a copy of the final code;
/// test functions that do not compile are dropped. Each failing expectation is recomputed by a second call that does not see
/// the expected value (request + code before + the test with its expected values hidden); only failures whose recomputed
/// value equals the test's expectation ("code_wrong") are shown to the builder for one fix,
/// which may decline. The fix is kept only if it builds and the package's tests still pass, else the tested state stands.
/// Offline (2026-10-07): 5 false alarms → no result got worse; 7 detected false successes → 5 became correct.
/// Exception to "protected tests never reach the model" (user decision 2026-10-07): only this examiner reads the visible
/// acceptance tests, as API examples, after the builder already passed them; the builder's prompts still never contain them.
enum BatchExaminerStage {
    /// Steps 1-3 (examiner, its run on a copy, second opinions) never decide the task: if any fails, the tested state stands.
    static func followUp(candidate: URL, root: URL, directory: URL, model: String, objective: String,
                         originals: [String: String], visibleTests: [String: String], permitted: [String], protected: Set<String>,
                         maxEdits: Int, maxLines: Int, editor: RecordedProjectFileEditor, isolated: IsolatedPackageExecution,
                         evidence: URL, budget: inout RequirementCoverage.Budget, record: BatchRunRecord,
                         reverificationEnabled: Bool = true) async throws -> [FileChangeProposal] {
        // Re-examination after an applied repair (2026-12-19 s-122 remeasure): the repair
        // made the examiner's own tests pass, yet the holdout still failed — passing the
        // tests that found the bug is not evidence the bug class is gone. One fresh,
        // independent examination of the repaired code (new scenario tests, blind
        // recomputation as usual) must also pass, or its confirmed finding gets one
        // more repair cycle. Bounded at two cycles; rollback still protects the state.
        var applied: [FileChangeProposal] = []
        for cycle in 1...2 {
            let finding: Finding
            do {
                guard let found = try await examine(candidate: candidate, root: root, directory: directory, model: model,
                    objective: objective, originals: originals, visibleTests: visibleTests, permitted: permitted,
                    allowed: cycle == 1 ? budget.allows(.examinerRepair) : true, record: record,
                    reverificationEnabled: reverificationEnabled) else { return applied }
                finding = found
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                record["examinerCheck"] = ["outcome": "examinerUnavailable (\(error))", "cycle": cycle]
                try record.save(); return applied
            }
            // repair() below overwrites "examinerCheck" with its own narrower dict (outcome,
            // confirmed, verdicts, examples, repairRounds), so the examination's own diagnostics
            // (assumptions, reverified expectation drops, elapsedSeconds, etc.) would otherwise
            // never reach the saved record. Snapshot them here, one entry per cycle.
            if let examination = record["examinerCheck"] as? [String: Any] {
                record.append("examinerExaminations", examination.merging(["cycle": cycle]) { _, new in new })
                try record.save()
            }
            let repaired = try await repair(finding, root: root, directory: directory, model: model, objective: objective,
                permitted: permitted, protected: protected, maxEdits: maxEdits, maxLines: maxLines, editor: editor,
                isolated: isolated, evidence: evidence, budget: &budget, record: record, cycle: cycle)
            if let check = record["examinerCheck"] as? [String: Any] {
                var entry = check; entry["cycle"] = cycle
                record.append("examinerCycles", entry); try record.save()
            }
            guard !repaired.isEmpty else { return applied }
            applied += repaired
        }
        return applied
    }

    /// Examiner activation-value measurement (2026-12-19, review follow-up): one examination of
    /// a gate-skipped low-risk change, exactly as the real examiner would run it, but never
    /// repaired — the production code, and the record aside from the measurement itself, end up
    /// exactly as they would with LowRiskSampling off. Recorded under "examinerLowRiskSample",
    /// never under "examinerCheck" (left absent, matching the gate-skip baseline), so this never
    /// looks like the real examiner ran for a task where the gate skipped it.
    static func measureOnly(candidate: URL, root: URL, directory: URL, model: String, objective: String,
                            originals: [String: String], visibleTests: [String: String], permitted: [String],
                            record: BatchRunRecord) async throws {
        do {
            _ = try await examine(candidate: candidate, root: root, directory: directory, model: model,
                objective: objective, originals: originals, visibleTests: visibleTests, permitted: permitted,
                allowed: true, record: record)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            record["examinerCheck"] = ["outcome": "examinerUnavailable (\(error))"]
        }
        record["examinerLowRiskSample"] = record["examinerCheck"]
        record["examinerCheck"] = nil
        try record.save()
    }

    struct Finding {
        let feedback: String; let confirmed: [String]; let verdicts: [String: String]; let examples: [String]
        let tests: String; let target: String; let visibleTests: [String: String]; let candidate: URL
        /// Measured failures in structured form for the repair diagnosis (2026-12-18).
        let entries: [ExaminerRepairDiagnosis.Entry]
        let invariantRules: [(test: String, rule: String, violations: [String])]
        /// Examiner tests that passed on the code before the repair; a fix must keep them passing.
        var passing: [String] = []
    }

    /// Runs the examiner file on a throwaway copy of `root` (OS sandbox); returns the test output.
    static func runExam(_ tests: String, candidate: URL, root: URL, target: String, visibleTests: [String: String],
                        evidence: URL, openHelpers: Bool = true,
                        fileName: String = "ExaminerScenarioTests.swift") async throws -> String {
        let exam = root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-exam")
        defer { try? FileManager.default.removeItem(at: exam) }
        try SecondCandidate.copy(root, to: exam)
        // Examiner tests imitate the visible tests' private helpers (c2-17 `loc`, c2-18 `bigClaim`, b5-15 `d`): open them
        // in this throwaway copy only, so the commonest compile failure cannot void the examination.
        for path in visibleTests.keys where openHelpers {
            let url = exam.appendingPathComponent(path)
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                try openingPrivateHelpers(text, except: topLevelNames(tests)).write(to: url, atomically: true, encoding: .utf8)
            }
        }
        try tests.write(to: exam.appendingPathComponent("Tests/\(target)/\(fileName)"), atomically: true, encoding: .utf8)
        let run = IsolatedPackageExecution(candidate: candidate, root: exam.resolvingSymlinksInPath(),
                                           taskID: exam.lastPathComponent + "-" + evidence.lastPathComponent,
                                           protectedPaths: visibleTests.keys.sorted())
        do { return try await run.execute(.test, evidence: evidence).output } catch { return SecondCandidate.latestReceiptOutput(evidence) }
    }

    /// The developer's own examples from the last accepted coverage plan (backlog #40, 2026-10-11), as cases to test.
    static func planExamples(_ record: BatchRunRecord) -> String {
        let plan = ((record["coveragePlans"] as? [[String: Any]])?.last?["plan"] as? [String: Any])?["requirements"] as? [[String: Any]]
        let examples = (plan ?? []).compactMap { ($0["example"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !examples.isEmpty else { return "" }
        // Plan self-consistency (Sakana review, 2026-12-17): the plan's examples are free
        // text, so only the examiner can execute them; it must derive each expected value
        // from the request and test that, so a wrong planned example surfaces as a
        // mismatch against the implementation instead of being copied into the check.
        return "\n\nThe developer planned with these examples (from the request; they may be wrong). Include a test for each one "
            + "whose expected value you get from the request itself, not from the example. If your value differs from the "
            + "developer's example, still test yours: that mismatch is exactly what this check exists to surface:\n"
            + examples.map { "- " + $0 }.joined(separator: "\n")
    }

    /// Everything `generateExaminerTests` produces, frozen (chappy review 2026-12-20 (d)1: a
    /// 4-condition comparison that calls the generator once per condition cannot isolate
    /// reverification's own value, because the generator's own randomness, not reverification,
    /// can account for any difference between conditions). `confirmFindings` can be replayed on
    /// the same `GeneratedTests` value as many times as needed, from byte-identical input.
    struct GeneratedTests {
        let tests: String; let kinds: [String: String]; let propertyRules: [String: String]
        let output: String; let format: String; let statedAssumptions: [String]
        let weak: [String]; let pruned: [String]; let target: String; let before: String
    }

    static func examine(candidate: URL, root: URL, directory: URL, model: String, objective: String,
                        originals: [String: String], visibleTests: [String: String], permitted: [String], allowed: Bool,
                        record: BatchRunRecord, reverificationEnabled: Bool = true) async throws -> Finding? {
        guard allowed else { return nil }
        // Foundation for measuring whether always-on examination earns its added time (2026-12-19
        // review: activation-condition value is unmeasured). elapsedSeconds is wall time for this
        // examination only, not the whole batch run.
        let examineStart = InferenceEnvironment.continuousSeconds()
        guard let generated = try await generateExaminerTests(candidate: candidate, root: root, directory: directory,
            model: model, objective: objective, originals: originals, visibleTests: visibleTests, permitted: permitted,
            record: record, examineStart: examineStart) else { return nil }
        return try await confirmFindings(generated, reverificationEnabled: reverificationEnabled, candidate: candidate,
            root: root, directory: directory, model: model, objective: objective, visibleTests: visibleTests,
            record: record, examineStart: examineStart)
    }

    /// Test generation only, split out of `examine()` (chappy review 2026-12-20 (d)1) so the
    /// reverification-value experiment can freeze one `GeneratedTests` and replay
    /// `confirmFindings` on it twice, reverification on and off, with no generation call in
    /// between. Production behaviour is unchanged: `examine()` still calls this once, then
    /// `confirmFindings` once, in the same order as before the split.
    static func generateExaminerTests(candidate: URL, root: URL, directory: URL, model: String, objective: String,
                        originals: [String: String], visibleTests: [String: String], permitted: [String],
                        record: BatchRunRecord, examineStart: Double) async throws -> GeneratedTests? {
        guard let testPath = visibleTests.keys.sorted().first else { return nil }
        let target = String(testPath.split(separator: "/")[1])
        let module = target.hasSuffix("Tests") ? String(target.dropLast(5)) : target
        var final: [String: String] = [:]
        for path in permitted where path.hasPrefix("Sources/") {
            final[path] = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        // The package before the change as the plan stage's exact file-map lines: SharedContextMessages turns them into the
        // same system message, so Backburner restores the plan stage's saved preamble instead of re-reading the package.
        let map = String(decoding: try JSONSerialization.data(withJSONObject: originals, options: [.sortedKeys]), as: UTF8.self)
        let before = "The production code BEFORE the change is the EDITABLE file map in the system message (complete; the "
            + "request may change parts of it; nothing is edited in this step).\nEDITABLE: \(map)\nREAD-ONLY: {}"
        func note(_ values: [String: Any]) throws {
            var values = values; values["elapsedSeconds"] = InferenceEnvironment.continuousSeconds() - examineStart
            record["examinerCheck"] = values; try record.save()
        }

        // 1. Examiner tests. First in the compact format (2026-10-10, backlog #33): the examiner writes only calls and expected
        // values or rules, and the harness writes the Swift. Measured on 112 runs with the blind recheck: alarms 8 of 8 right
        // (the Swift format: 10 of 12), every run with a verdict once diagnostics were one line each. When the compact format
        // gives no runnable test, the examiner writes Swift as before.
        let context = """
        You are an independent examiner. A developer changed a Swift package to satisfy this request:
        \(objective)

        \(before)

        You cannot see the new implementation. Declarations of the production code after the change:
        \(final.sorted { $0.key < $1.key }.map { "// \($0.key)\n" + SecondCandidate.signatures($0.value) }.joined(separator: "\n"))

        Existing tests (they already pass; use them to see how the API is called):
        \(visibleTests.sorted { $0.key < $1.key }.map { "// \($0.key)\n\($0.value)" }.joined(separator: "\n"))

        Write 5-8 tests that check what the existing tests do not. Include at least one test for EACH of: (a) the boundaries \
        of every rule the request relies on, including rules defined only in the code's comments or constants (the first and \
        last value inside a range and the first value outside it); (b) input the request or the existing code treats as invalid \
        or empty (expect the error or empty result the code already uses for such input); (c) existing behaviour the request \
        does not change, using a case right next to the change; (d) every place or output the request names. Use only the \
        declared API. You may call the helpers and fixtures of the existing tests directly (they are available to your tests); \
        do not copy or redefine them. Swift String has no integer subscript (use Array(s) or prefix/dropFirst).
        """
        let planned = planExamples(record)
        let compactPrompt = context + planned + "\n\n" + compactFormat
        let swiftPrompt = context + planned + "\n\nWrite them as ONE new Swift Testing file (import Testing, @testable import \(module), "
            + "@Test func ... with #expect). Give test functions new unique names. Return the Swift source only, in one ```swift block."

        // 2. Run on a copy of the final code; drop test functions that do not compile (one slip must not void the rest).
        var tests = "", kinds: [String: String] = [:], propertyRules: [String: String] = [:], output = ""
        var pruned: [String] = [], format = "compact"
        func runPruning(_ label: String) async throws {
            for round in 0..<3 {
                output = try await runExam(tests, candidate: candidate, root: root, target: target, visibleTests: visibleTests,
                                           evidence: directory.appendingPathComponent("examiner-\(label)-\(round)"))
                let bad = Set(SecondCandidate.matches(#"ExaminerScenarioTests\.swift:(\d+):\d+: error:"#, in: output).compactMap(Int.init))
                guard !bad.isEmpty else { break }
                let (kept, removed) = prune(tests, errorLines: bad)
                guard !removed.isEmpty else { break }
                tests = kept; pruned += removed
            }
        }
        let compactResponse = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
            messages: SharedContextMessages.messages(for: compactPrompt), maximumOutputTokens: 2600, temperature: examinerTemperature))
        (tests, kinds, propertyRules) = compactTests(compactResponse, module: module)
        let statedAssumptions = assumptions(compactResponse)
        if !kinds.isEmpty { try await runPruning("compact") }
        // Backlog #38 (2026-10-10, after swarm-orchestrator's "a passing check must be shown able to fail"): a test of what
        // the request changes (aspects a and d) that also passes on the code BEFORE the change does not check the change.
        // Such tests are replaced once by tests the old code would fail.
        var weak: [String] = []
        if !kinds.isEmpty {
            let aspects = compactAspects(compactResponse)
            let passing = Set(SecondCandidate.matches(#"✔ Test (examiner_\w+)\(\) passed"#, in: output))
            let candidates = passing.filter { ["a", "d"].contains(aspects[$0] ?? "") }.sorted()
            if !candidates.isEmpty, let before = try? ExampleCheckStage.beforeCopy(of: root, originals: originals) {
                defer { try? FileManager.default.removeItem(at: before) }
                let subset = "import Foundation\nimport Testing\n@testable import \(module)\n\n"
                    + candidates.map { testBody($0, in: tests) }.joined(separator: "\n\n") + "\n"
                let old = try await runExam(subset, candidate: candidate, root: before.resolvingSymlinksInPath(), target: target,
                                            visibleTests: visibleTests, evidence: directory.appendingPathComponent("examiner-before"))
                weak = Set(SecondCandidate.matches(#"✔ Test (examiner_\w+)\(\) passed"#, in: old)).intersection(candidates).sorted()
            }
            if !weak.isEmpty {
                let ask = compactPrompt + "\n\nThese tests pass on the code BEFORE the change too, so they do not check what the "
                    + "request changes:\n" + weak.map { testBody($0, in: tests) }.joined(separator: "\n\n")
                    + "\n\nWrite replacement tests in the same format, for cases where the code before the change gives a different "
                    + "result than the request requires. Use new test names."
                let more = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                    messages: SharedContextMessages.messages(for: ask), maximumOutputTokens: 1800, temperature: examinerTemperature))
                let (extra, extraKinds, extraRules) = compactTests(more, module: module)
                let fresh = extraKinds.filter { kinds[$0.key] == nil }
                if !fresh.isEmpty {
                    let bodies = fresh.keys.sorted().map { testBody($0, in: extra) }
                    tests += "\n" + bodies.joined(separator: "\n\n") + "\n"
                    kinds.merge(fresh) { first, _ in first }
                    propertyRules.merge(extraRules.filter { fresh[$0.key] != nil }) { first, _ in first }
                    try await runPruning("compact-replaced")
                }
            }
        }
        // Counterexample coverage (2026-12-19 batch 15 s-171): the examiner stated the exact
        // dangerous assumption and a concrete counterexample, but its test blocks never covered
        // it, so a false success escaped as failuresNotConfirmed. The prompt already demands
        // coverage; enforce it with one conversion call that turns each stated counterexample
        // into a compact test block. The blind recheck still gates any alarm, so a wrong
        // converted expectation cannot confirm itself.
        if !kinds.isEmpty, statedAssumptions.contains(where: { $0.hasPrefix("COUNTEREXAMPLE") }) {
            let ask = compactPrompt + "\n\nYou stated these assumptions and counterexamples:\n"
                + statedAssumptions.joined(separator: "\n")
                + "\n\nWrite one NEW test block in the same format for EACH counterexample above, using its concrete "
                + "input as the call and deriving the expected value from the request itself. Use new test names "
                + "starting with counterexample. Do not repeat tests you already wrote."
            if let more = try? await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                messages: SharedContextMessages.messages(for: ask), maximumOutputTokens: 1800, temperature: examinerTemperature)) {
                let (extra, extraKinds, extraRules) = compactTests(more, module: module)
                let fresh = extraKinds.filter { kinds[$0.key] == nil }
                if !fresh.isEmpty {
                    let bodies = fresh.keys.sorted().map { testBody($0, in: extra) }
                    tests += "\n" + bodies.joined(separator: "\n\n") + "\n"
                    kinds.merge(fresh) { first, _ in first }
                    propertyRules.merge(extraRules.filter { fresh[$0.key] != nil }) { first, _ in first }
                    try await runPruning("compact-counterexamples")
                }
            }
        }
        if Set(SecondCandidate.matches(#"[✔✘] Test (examiner_\w+)\(\)"#, in: output)).isEmpty {
            // Plain code, not a JSON string: long Swift escaped inside JSON broke or hit the limit (c2-09, c2-18
            // "Unterminated string"); fence lines are dropped wherever they are (the closing fence is often missing).
            format = "swift"; kinds = [:]
            let response = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                messages: SharedContextMessages.messages(for: swiftPrompt), maximumOutputTokens: 4096, temperature: examinerTemperature))
            let raw = response.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
                .joined(separator: "\n")
            guard raw.contains("@Test") else {
                try? response.write(to: directory.appendingPathComponent("examiner-response.txt"), atomically: true, encoding: .utf8)
                try note(["outcome": "noExaminerTests", "responseBytes": response.utf8.count]); return nil
            }
            tests = prefixingTestFunctions(raw)
            try await runPruning("swift")
        }
        return GeneratedTests(tests: tests, kinds: kinds, propertyRules: propertyRules, output: output, format: format,
                              statedAssumptions: statedAssumptions, weak: weak, pruned: pruned, target: target, before: before)
    }

    /// Reverse-verification, crash isolation and blind-recomputation confirmation, split out of
    /// `examine()` (chappy review 2026-12-20 (d)1) to take a frozen `GeneratedTests` instead of
    /// generating its own. Called once from `examine()` in normal production use, and twice (on
    /// the same frozen input, reverification on and off) by the reverification-value experiment.
    static func confirmFindings(_ generated: GeneratedTests, reverificationEnabled: Bool, candidate: URL, root: URL,
                        directory: URL, model: String, objective: String, visibleTests: [String: String],
                        record: BatchRunRecord, examineStart: Double) async throws -> Finding? {
        let target = generated.target, before = generated.before
        var tests = generated.tests, output = generated.output, pruned = generated.pruned
        let kinds = generated.kinds, propertyRules = generated.propertyRules
        let format = generated.format, statedAssumptions = generated.statedAssumptions, weak = generated.weak
        func note(_ values: [String: Any]) throws {
            var values = values; values["elapsedSeconds"] = InferenceEnvironment.continuousSeconds() - examineStart
            record["examinerCheck"] = values; try record.save()
        }
        func runPruning(_ label: String) async throws {
            for round in 0..<3 {
                output = try await runExam(tests, candidate: candidate, root: root, target: target, visibleTests: visibleTests,
                                           evidence: directory.appendingPathComponent("examiner-\(label)-\(round)"))
                let bad = Set(SecondCandidate.matches(#"ExaminerScenarioTests\.swift:(\d+):\d+: error:"#, in: output).compactMap(Int.init))
                guard !bad.isEmpty else { break }
                let (kept, removed) = prune(tests, errorLines: bad)
                guard !removed.isEmpty else { break }
                tests = kept; pruned += removed
            }
        }
        // Reverse-verification of every `== <literal>` assertion (2026-12-19 s-171 remeasure):
        // a test that fails after running is only as trustworthy as the expectation it was built
        // on, whichever path produced it (compact, counterexample-converted, or this free-form
        // Swift fallback — a remeasure found the wrong expectation specifically in the fallback,
        // bundled with a correct one in the same test function). Runs after both generation
        // paths but before crash isolation, so a refreshed `output` (one more exam run, only
        // when something was actually dropped) is what crash isolation and the blind recheck see.
        // Examiner activation-value measurement (chappy review 2026-12-20 (d)4, condition B:
        // examiner+repair, reverification off) — a toggle to measure reverification's own
        // marginal effect, never a production default change (reverificationEnabled: Bool = true).
        var reverified: [String: String] = [:]
        if reverificationEnabled {
            let (reverifiedTests, drops) = try await reverifyExpectations(tests: tests, objective: objective,
                before: before, visibleTests: visibleTests, model: model, output: output, evidence: directory)
            reverified = drops
            if !drops.isEmpty {
                tests = reverifiedTests
                try await runPruning("reverified")
            }
        }
        // An examiner run that stopped early is not a pass (2026-12-19 s-171: negative-count
        // trap, no completed test, recorded examinerPassed; 2026-12-23 s-215: the same for a run
        // stopped at the time limit, whose output is empty). Isolate each test without a result
        // in its own run; a test that crashes alone becomes a synthetic failure for the blind
        // recheck, the rest report normally. A test that gives no result alone either, or is not
        // reached (12 runs at most, and 3 that use up the whole time limit), stays unfinished.
        var unfinished = unfinishedExaminerTests(tests, in: output)
        if !unfinished.isEmpty {
            let header = tests.components(separatedBy: "@Test").first ?? ""
            var isolated = "", withoutOutput = 0
            for name in unfinished.prefix(12) where withoutOutput < 3 {
                let subset = header + testBody(name, in: tests) + "\n"
                let single = try await runExam(subset, candidate: candidate, root: root, target: target,
                                               visibleTests: visibleTests,
                                               evidence: directory.appendingPathComponent("examiner-isolated-\(name)"))
                isolated += single + "\n"
                if single.isEmpty { withoutOutput += 1 }
                if !crashedExaminerTests(in: single).isEmpty {
                    if let synthetic = syntheticCrashFailure(name: name, in: tests) { isolated += synthetic + "\n" }
                } else if !unfinishedExaminerTests(subset, in: single).isEmpty {
                    continue
                }
                unfinished.removeAll { $0 == name }
            }
            output += "\n" + isolated
        }
        // Kept for audit (2026-10-10: two alarms on C2 could not be checked by hand because the tests were not saved).
        try? tests.write(to: directory.appendingPathComponent("examiner-tests.swift"), atomically: true, encoding: .utf8)
        try? output.write(to: directory.appendingPathComponent("examiner-output.txt"), atomically: true, encoding: .utf8)
        let failing = Set(SecondCandidate.matches(#"✘ Test (examiner_\w+)\(\) (?:failed|recorded)"#, in: output)).sorted()
        // A rule (property) that fails is shown as something to look at, never as an alarm: on 112 runs 5 of 9 were right.
        let properties = failing.filter { kinds[$0] == "property" }.map { name in
            propertyRules[name] ?? name
        }
        // An invariant that fails is different (2026-12-17): there is no model-computed
        // expected value to be wrong, and the violating input was generated by the
        // harness, not chosen by the model. It still gets one auxiliary confirmation
        // (does the request require this rule?) before it can alarm, below.
        let invariantFailures = failing.filter { kinds[$0] == "invariant" }
        let failed = failing.filter { kinds[$0] != "property" && kinds[$0] != "invariant" }
        let passing = Set(SecondCandidate.matches(#"✔ Test (examiner_\w+)\(\) passed"#, in: output)).sorted()
        guard !failed.isEmpty || !invariantFailures.isEmpty else {
            // Passed only when there was a test and every test gave a result.
            let complete = unfinished.isEmpty && tests.contains("func examiner_")
            try note(["outcome": complete ? "examinerPassed" : "examinerIncomplete", "unfinished": unfinished,
                      "pruned": pruned, "format": format, "properties": properties, "weak": weak,
                      "assumptions": statedAssumptions, "reverified": reverified]); return nil
        }

        // 3. Blind recomputation (2026-10-09). The old second opinion saw the test's expected value and the new code's value
        // and agreed with the test almost always (27B confirmed 39 failures; qwen3.6 agreed with 36), including tests that
        // were simply wrong (c1-02 wrong separator, b5-08 miscounted quotes). Now each failed `#expect(a == b)` is shown with
        // every expected value hidden, and the model computes `a` from the request and the code before the change. Alarm only
        // when its value equals the test's expectation and differs from what the new code returned. Measured on 112 runs
        // (83 fixed + 29 fresh): alarms 9 of 10 right (27B with the old second opinion: 17 of 30), 1 genuine run in 82 flagged.
        var confirmed: [String] = [], verdicts: [String: String] = [:], examples: [String] = []
        var entries: [ExaminerRepairDiagnosis.Entry] = []
        var asked = 0, blind: [[String: String]] = []
        for name in failed {
            let body = testBody(name, in: tests)
            var verdict = "unclear"
            for failure in expectationFailures(of: name, in: output) where asked < 4 {
                asked += 1
                // Only THIS expectation is hidden, not every one in the function (2026-12-20,
                // found live in s-171: a function with two #expect lines left both hidden at
                // once, and asked for "result" the model answered with the OTHER line's hidden
                // count instead — nothing disambiguated which <hidden> the question meant).
                let masked = maskingOnlyThisExpectation(body, expression: failure.expression, written: failure.expected)
                let check = """
                A developer was asked to change a Swift package:
                \(objective)

                \(before)

                Existing tests (fixtures and helpers used below are defined here):
                \(visibleTests.sorted { $0.key < $1.key }.map { "// \($0.key)\n\($0.value)" }.joined(separator: "\n"))

                A test (its expected values are hidden):
                \(masked)

                If the request is implemented correctly, what does this Swift expression return in that test?
                \(failure.expression)

                First, under the heading RULES, quote word for word every comment, constant and condition in the code before \
                the change that affects this value (including the ones that look unrelated to the request, such as grace periods, \
                rounding and what counts toward a limit). Mark each one KEPT or CHANGED BY THE REQUEST; a rule is changed only \
                when the request says so. Then work it out step by step from the request and the code before the change, using \
                every KEPT rule (change only what the request asks). Then end with three lines:
                CASE: <in Japanese, one short sentence without code: the situation this test sets up, in the words of the request>
                WHAT: <in Japanese, a few words without code: what this value is, e.g. 各人の源泉徴収額>
                VALUE: <the value as a Swift literal, or throws if it throws an error>
                """
                // Quoting the rules first (#45, 2026-10-12): the wrong alarms that were not arithmetic slips came from a rule the
                // working left out (c2-01: the grace period counts toward the blocks). On 31 past rechecks, with the calculator:
                // right alarms 15 of 17 kept, wrong alarms 3 → 0. The quotes make the working longer, hence 3000 tokens.
                var answer = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                    messages: SharedContextMessages.messages(for: check), maximumOutputTokens: 3000, temperature: recheckTemperature))
                if SecondCandidate.matches(#"(?m)VALUE:\s*`?(.+?)`?\s*$"#, in: answer).isEmpty {
                    // The working ran out of tokens before the last line (c2-01, c2-05, c2-14 offline): ask for it.
                    answer += "\n" + (try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                        messages: SharedContextMessages.messages(for: check + "\n\nYour working so far:\n" + String(answer.suffix(3000))
                            + "\n\nNow give only the final line `VALUE: <the value as a Swift literal>`."), maximumOutputTokens: 200, temperature: recheckTemperature)))
                }
                var value = SecondCandidate.matches(#"(?m)VALUE:\s*`?(.+?)`?\s*$"#, in: answer).last ?? ""
                var result = blindVerdict(value: value, expected: failure.expected, actual: failure.actual)
                // An alarm resting on a slip in hand arithmetic is worked out again with the calculator's results (#44).
                let slips = result == "code_wrong" ? ArithmeticCheck.wrongSteps(in: answer) : []
                if !slips.isEmpty {
                    let redo = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                        messages: SharedContextMessages.messages(for: check + "\n\nYour working:\n" + String(answer.suffix(4000))
                            + "\n\nA calculator checked your arithmetic. These steps were wrong; the right results are: "
                            + slips.joined(separator: "; ") + ". Redo the working with them and end with the same three lines."),
                        maximumOutputTokens: 2000, temperature: recheckTemperature))
                    if let redone = SecondCandidate.matches(#"(?m)VALUE:\s*`?(.+?)`?\s*$"#, in: redo).last {
                        answer = redo; value = redone
                        result = blindVerdict(value: value, expected: failure.expected, actual: failure.actual)
                    }
                }
                // Kept for diagnosis: on C2 (2026-10-09) every in-pipeline recheck came back "unclear".
                blind.append(["test": name, "expression": failure.expression, "expected": failure.expected,
                              "actual": failure.actual, "value": value, "tail": String(answer.suffix(300))]
                             .merging(slips.isEmpty ? [:] : ["arithmetic": slips.joined(separator: "; ")]) { $1 })
                if result == "code_wrong" {
                    verdict = result
                    entries.append(.init(test: name, kind: "expectation", expression: failure.expression,
                                         expected: failure.expected, observed: failure.actual))
                    examples.append(plainExample(answer: answer, failure: failure))
                } else if verdict == "unclear" { verdict = result }
            }
            verdicts[name] = verdict
            if verdict == "code_wrong" { confirmed.append(name) }
            if expectationFailures(of: name, in: output).isEmpty { blind.append(["test": name, "parsed": "no failed expectation"]) }
        }
        // Invariant violations: the violation itself is measured, so the only question
        // left is whether the request requires the rule. One cold, counterexample-framed
        // re-ask per violated invariant (at most two); unconfirmed ones are only shown.
        var invariantVerdicts: [String: String] = [:]
        var invariantChecks: [String: [String: String]] = [:]
        for name in invariantFailures.prefix(2) {
            let rule = propertyRules[name] ?? name
            let violationDetail = invariantViolations(of: name, in: output).joined(separator: "\n")
            let answer = (try? await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                messages: SharedContextMessages.messages(for: invariantConfirmationPrompt(
                    objective: objective, before: before, rule: rule, failureDetail: violationDetail)),
                maximumOutputTokens: 700, temperature: recheckTemperature))) ?? ""
            let ruleVerdict = invariantVerdict(answer)
            // Second, orthogonal re-ask only when the rule is required (chappy 2026-12-20 11:26
            // (b)): does the concrete input/result pair actually violate it, judged independently
            // of the examiner's own comparison code? Catches a buggy invariant expression (s-171)
            // that the "is the rule required" question alone cannot.
            var violationVerdict = "unclear"
            if ruleVerdict == "invariant_confirmed" {
                let violationAnswer = (try? await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                    messages: SharedContextMessages.messages(for: invariantViolationIndependentCheckPrompt(
                        rule: rule, violationDetail: violationDetail)),
                    maximumOutputTokens: 400, temperature: recheckTemperature))) ?? ""
                violationVerdict = invariantViolationVerdict(violationAnswer)
            }
            let status = combinedInvariantStatus(ruleVerdict: ruleVerdict, violationVerdict: violationVerdict)
            invariantVerdicts[name] = status
            invariantChecks[name] = ["ruleVerdict": ruleVerdict, "violationVerdict": violationVerdict, "status": status]
            verdicts[name] = status
            if status == "independentlyConfirmed" {
                confirmed.append(name)
                examples.append(rule)
            }
        }
        guard !confirmed.isEmpty else {
            try note(["outcome": "failuresNotConfirmed", "verdicts": verdicts, "pruned": pruned, "blind": blind,
                      "unfinished": unfinished, "format": format, "properties": properties, "weak": weak,
                      "invariants": invariantVerdicts, "invariantChecks": invariantChecks,
                      "assumptions": statedAssumptions, "reverified": reverified]); return nil
        }
        try note(["outcome": "confirmed", "confirmed": confirmed, "verdicts": verdicts, "examples": examples, "blind": blind,
                  "unfinished": unfinished, "format": format, "properties": properties, "weak": weak,
                  "invariants": invariantVerdicts, "invariantChecks": invariantChecks,
                  "assumptions": statedAssumptions, "reverified": reverified])

        let invariantSection = confirmed.filter { kinds[$0] == "invariant" }.map { name in
            "Violated rule: \(propertyRules[name] ?? name)\n" + failureDetail(name, in: output)
        }.joined(separator: "\n")
        let invariantRules: [(test: String, rule: String, violations: [String])] =
            confirmed.filter { kinds[$0] == "invariant" }.map {
                (test: $0, rule: propertyRules[$0] ?? $0, violations: invariantViolations(of: $0, in: output))
            }
        let structured = ExaminerRepairDiagnosis.structuredBlock(entries: entries, invariantRules: invariantRules)
        let feedback = "Your change passed the existing tests, but an independent reviewer's test for the request fails:\n"
            + confirmed.map { testBody($0, in: tests) }.joined(separator: "\n\n")
            + "\n\nWhat your code returned:\n" + confirmed.map { failureDetail($0, in: output) }.joined(separator: "\n")
            + (invariantSection.isEmpty ? "" : "\n\n" + invariantSection)
            + "\n\n" + structured
            + "\n\nIf the request asks for what this test expects, fix the code. If the test expects something the request does "
            + "not ask for or miscalculates, return {\"edits\":[]}."
        // An unfinished test would stop every run after a fix as well, and no fix could be kept.
        return Finding(feedback: feedback, confirmed: confirmed, verdicts: verdicts, examples: examples,
                       tests: removingTests(named: Set(unfinished), from: tests),
                       target: target, visibleTests: visibleTests, candidate: candidate,
                       entries: entries, invariantRules: invariantRules, passing: passing)
    }
}

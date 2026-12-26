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
}

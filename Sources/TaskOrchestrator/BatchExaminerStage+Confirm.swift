import Foundation
import HarnessCore
import HarnessExecution

extension BatchExaminerStage {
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

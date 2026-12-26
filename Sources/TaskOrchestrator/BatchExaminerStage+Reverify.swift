import Foundation
import HarnessCore
import HarnessExecution

extension BatchExaminerStage {
    /// Examiner tests that started but never finished because the test process crashed
    /// (2026-12-19 s-171 remeasure: generated code trapped on a negative count, no test
    /// completed, and the examination was recorded as examinerPassed). A crash is a
    /// failure to isolate, never a pass.
    static func crashedExaminerTests(in output: String) -> [String] {
        guard output.contains("Fatal error") || output.contains("unexpected signal") else { return [] }
        let started = Set(SecondCandidate.matches(#"◇ Test (examiner_\w+)\(\) started"#, in: output))
        let finished = Set(SecondCandidate.matches(#"[✔✘] Test (examiner_\w+)\(\)"#, in: output))
        return started.subtracting(finished).sorted()
    }

    /// Examiner tests without a result because their run stopped early: at the time limit (then there is no output at all),
    /// by a crash, or before it was built (2026-12-23, s-215: an endless loop in the new code was recorded as
    /// examinerPassed). In a run that reached its end a missing result line does not count: SwiftPM's stderr warning is
    /// printed into the middle of one line of most long outputs.
    static func unfinishedExaminerTests(_ tests: String, in output: String) -> [String] {
        guard !reachedEnd(output) else { return [] }
        let finished = Set(SecondCandidate.matches(#"[✔✘] Test (examiner_\w+)\(\)"#, in: output))
        return Set(SecondCandidate.matches(#"func (examiner_\w+)\("#, in: tests)).subtracting(finished).sorted()
    }

    /// The tests of `passing` (passed before a fix) that the run after it does not show passing any more: failed, or without
    /// a result in a run that stopped early.
    static func brokenExaminerTests(_ passing: [String], in output: String) -> [String] {
        let failed = Set(SecondCandidate.matches(#"✘ Test (examiner_\w+)\(\)"#, in: output))
        let passed = Set(SecondCandidate.matches(#"✔ Test (examiner_\w+)\(\) passed"#, in: output))
        let ended = reachedEnd(output)
        return passing.filter { failed.contains($0) || !(ended || passed.contains($0)) }
    }

    /// A synthetic failure block for a test that crashed in isolation, in the shape
    /// expectationFailures parses, so the blind recheck can still confirm the expected
    /// value from the request before any repair is asked for. nil when the crash's own cause is
    /// visible right in the test's body, not anything the candidate's code did (2026-12-22 Stage 4,
    /// rep3 s-209: a `Fatal error` was the test's own dictionary literal repeating a key — the
    /// reference solution crashes on it too — yet the written expectation went on to be confirmed
    /// and indicted as a candidate defect; eval/unseen-stage4-20261222/RESULTS.md「examinerのテスト
    /// 自身のクラッシュが、コードの欠陥として確定する」). Reuses `DuplicateLiteralKeyCheck`, the same
    /// detector a generated app's own source is checked with, against the test's own body.
    static func syntheticCrashFailure(name: String, in tests: String) -> String? {
        let body = testBody(name, in: tests)
        guard DuplicateLiteralKeyCheck.duplicates(in: body).isEmpty else { return nil }
        guard let expression = SecondCandidate.matches(#"#expect\((?:try )?(.+?) == "#, in: body).first,
              let expected = SecondCandidate.matches(#"(?m)#expect\((?:try )?.+? == (.+?)\)\s*$"#, in: body).first
        else { return "✘ Test \(name)() failed (crashed)" }
        return "✘ Test \(name)() recorded an issue: Expectation failed: \(expression) == \(expected)\n"
            + "↳ \(expression) → throws"
    }

    /// One independent derivation of a masked expression's value, from the request and the code
    /// before the change: quote the affecting rules word for word first, work it out step by
    /// step, then end with VALUE. Retries once if the VALUE line is missing. Shared by the
    /// post-run blind recheck and the pre-run reverse verification of `expect:` tests below, so
    /// a tightened confirmation prompt improves both without being written twice.
    static func deriveValueOnce(expression: String, masked: String, objective: String, before: String,
                                visibleTests: [String: String], model: String,
                                temperature: Double = recheckTemperature) async throws -> String {
        let check = """
        A developer was asked to change a Swift package:
        \(objective)

        \(before)

        Existing tests (fixtures and helpers used below are defined here):
        \(visibleTests.sorted { $0.key < $1.key }.map { "// \($0.key)\n\($0.value)" }.joined(separator: "\n"))

        A test (its expected values are hidden):
        \(masked)

        If the request is implemented correctly, what does this Swift expression return in that test?
        \(expression)

        First, under the heading RULES, quote word for word every comment, constant and condition in the code before \
        the change that affects this value (including the ones that look unrelated to the request, such as grace periods, \
        rounding and what counts toward a limit). Mark each one KEPT or CHANGED BY THE REQUEST; a rule is changed only \
        when the request says so. Then work it out step by step from the request and the code before the change, using \
        every KEPT rule (change only what the request asks). Then end with three lines:
        CASE: <in Japanese, one short sentence without code: the situation this test sets up, in the words of the request>
        WHAT: <in Japanese, a few words without code: what this value is, e.g. 各人の源泉徴収額>
        VALUE: <the value as a Swift literal, or throws if it throws an error>
        """
        var answer = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
            messages: SharedContextMessages.messages(for: check), maximumOutputTokens: 3000, temperature: temperature))
        if SecondCandidate.matches(#"(?m)VALUE:\s*`?(.+?)`?\s*$"#, in: answer).isEmpty {
            answer += "\n" + (try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
                messages: SharedContextMessages.messages(for: check + "\n\nYour working so far:\n" + String(answer.suffix(3000))
                    + "\n\nNow give only the final line `VALUE: <the value as a Swift literal>`."), maximumOutputTokens: 200, temperature: temperature)))
        }
        return SecondCandidate.matches(#"(?m)VALUE:\s*`?(.+?)`?\s*$"#, in: answer).last ?? ""
    }

    /// A genuinely different derivation method (chappy review 2026-12-19 (a): "別の計算順序・
    /// 説明形式による逆算" — Derivation B in their table), not just a different temperature.
    /// Where `deriveValueOnce` quotes the rules first and then reasons forward from this test's
    /// actual numbers, this restates the rule as a standalone algorithm BEFORE looking at the
    /// test's concrete inputs at all, then substitutes them in as an explicit trace table, not
    /// prose. A misreading specific to "reason forward from this test's own numbers" has a real
    /// chance of not recurring under a different order and format. Measured (not yet wired into
    /// production reverification) by ReverificationCorrelationLiveTests before any decision to
    /// replace or add to the temperature-only second opinion.
    static func deriveValueAlternateMethod(expression: String, masked: String, objective: String, before: String,
                                           visibleTests: [String: String], model: String) async throws -> String {
        let check = """
        A developer was asked to change a Swift package:
        \(objective)

        \(before)

        Existing tests (fixtures and helpers used below are defined here):
        \(visibleTests.sorted { $0.key < $1.key }.map { "// \($0.key)\n\($0.value)" }.joined(separator: "\n"))

        A test (its expected values are hidden):
        \(masked)

        If the request is implemented correctly, what does this Swift expression return in that test?
        \(expression)

        Do this in two separate passes.
        PASS 1 — write the complete rule as a numbered, general algorithm in plain words, using variable names, \
        not this test's actual numbers (e.g. "1. Compute X as ...", "2. If X exceeds the limit, ..."). Do this \
        from the request and the code before the change alone, before looking at the test's concrete inputs at all.
        PASS 2 — a line-by-line TRACE table, substituting this test's actual inputs into your PASS 1 algorithm \
        one step at a time. Each line: the step number, the substituted expression, and its computed result — \
        no prose, just the substitution and arithmetic.
        Then end with three lines:
        CASE: <in Japanese, one short sentence without code: the situation this test sets up, in the words of the request>
        WHAT: <in Japanese, a few words without code: what this value is>
        VALUE: <the value as a Swift literal, or throws if it throws an error>
        """
        let answer = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
            messages: SharedContextMessages.messages(for: check), maximumOutputTokens: 3000, temperature: recheckTemperature))
        return SecondCandidate.matches(#"(?m)VALUE:\s*`?(.+?)`?\s*$"#, in: answer).last ?? ""
    }

    /// Every bare `== <literal>` assertion in each `@Test` function, by name — regardless of
    /// which generation path wrote it (compact, its counterexample conversion, or the free-form
    /// Swift fallback). A function with several `#expect` lines yields one entry per line, which
    /// is what let one wrong fallback literal hide next to a correct one in the same function.
    /// Not a flat line-anchored regex (2026-12-19 batch15 regression, s-167 live: an invariant
    /// block's `#expect(cond ? result == a : result <= b, "message")` has its own nested `==`
    /// inside the ternary; a regex ending at the line's last `)` swallowed the whole thing as if
    /// it were one bare equality, and the invariant test — unrelated to any written literal —
    /// was dropped as a side effect). Each `#expect(...)`'s argument list is extracted by
    /// balanced-paren/bracket/brace/string scanning, then accepted as a bare equality only when
    /// it has no TOP-LEVEL comma (a second, message argument means property/invariant/throws,
    /// not `a == b`) and exactly one top-level ` == `.
    static func expectationLiterals(in tests: String) -> [(name: String, literals: [(expression: String, written: String)])] {
        var out: [(name: String, literals: [(expression: String, written: String)])] = []
        for name in Set(SecondCandidate.matches(#"func (examiner_\w+)\("#, in: tests)).sorted() {
            let body = testBody(name, in: tests)
            var literals: [(expression: String, written: String)] = []
            var searchStart = body.startIndex
            while let openRange = body.range(of: "#expect(", range: searchStart..<body.endIndex) {
                guard let (args, end) = balancedParenContents(in: body, openAt: openRange.upperBound) else { break }
                if let pair = splitBareEquality(args) { literals.append(pair) }
                searchStart = end
            }
            if !literals.isEmpty { out.append((name: name, literals: literals)) }
        }
        return out
    }

    /// From just after a call's opening `(`, the text up to its matching `)` and the index past
    /// it — tracking `()`/`[]`/`{}` depth and skipping string-literal contents (escapes included)
    /// so a nested call, collection literal or string cannot end the scan early. nil if unbalanced.
    static func balancedParenContents(in text: String, openAt start: String.Index) -> (text: String, end: String.Index)? {
        var depth = 1, index = start, inString = false, escaped = false
        while index < text.endIndex {
            let ch = text[index]
            if inString {
                if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
            } else {
                switch ch {
                case "\"": inString = true
                case "(", "[", "{": depth += 1
                case ")":
                    depth -= 1
                    if depth == 0 { return (String(text[start..<index]), text.index(after: index)) }
                case "]", "}": depth -= 1
                default: break
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// True for a comma at nesting depth 0 only (ignores one inside `()`/`[]`/`{}` or a string).
    static func hasTopLevelComma(_ text: String) -> Bool {
        var depth = 0, inString = false, escaped = false
        for ch in text {
            if inString {
                if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
                continue
            }
            switch ch {
            case "\"": inString = true
            case "(", "[", "{": depth += 1
            case ")", "]", "}": depth -= 1
            case ",": if depth == 0 { return true }
            default: break
            }
        }
        return false
    }

    /// The top-level ` == ` split of a `#expect(...)` call's argument text — a bare `a == b`,
    /// never `boolExpr, "message"` (one top-level comma means property/invariant/throws, not an
    /// equality literal, regardless of any `==` nested inside `boolExpr`). nil when there is no
    /// such split.
    static func splitBareEquality(_ argsRaw: String) -> (expression: String, written: String)? {
        var args = argsRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        if args.hasPrefix("try ") { args.removeFirst(4) }
        guard !hasTopLevelComma(args) else { return nil }
        var depth = 0, inString = false, escaped = false
        var index = args.startIndex
        while index < args.endIndex {
            let ch = args[index]
            if inString {
                if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
                index = args.index(after: index); continue
            }
            switch ch {
            case "\"": inString = true
            case "(", "[", "{": depth += 1
            case ")", "]", "}": depth -= 1
            case "=" where depth == 0:
                let next = args.index(after: index)
                if next < args.endIndex, args[next] == "=", index > args.startIndex, args[args.index(before: index)] == " ",
                   args.index(after: next) < args.endIndex, args[args.index(after: next)] == " " {
                    let expression = String(args[args.startIndex..<args.index(before: index)]).trimmingCharacters(in: .whitespaces)
                    let written = String(args[args.index(after: next)...]).trimmingCharacters(in: .whitespaces)
                    return (expression, written)
                }
            default: break
            }
            index = args.index(after: index)
        }
        return nil
    }

    /// Reverse-verifies every assertion `expectationLiterals` finds before anything runs
    /// (2026-12-19 s-171: the examiner's hypothesis named the exact defect, but every expected
    /// value it wrote for it was wrong, so the confirmed failure the blind recheck needs never
    /// existed to find — the gap was upstream of confirmation, in how the expectation was
    /// generated). The written value is never trusted from the single call that wrote it: one
    /// independent derivation, blind to that literal, must agree; if not, a second decides. Two
    /// independent reads disagreeing with the written value drop the whole test before it is
    /// ever run, rather than let a wrong expectation stand as the one chance to confirm a real
    /// defect (or falsely confirm a correct one).
    /// `evidence`, when given, keeps the full body of every dropped test on disk — one file per
    /// test, named by it — before it is removed from `tests`. Without this, only the terse
    /// "written X; independently derived Y" reason survives, which has no call expression or
    /// setup left to re-execute: an offline false-positive audit (does the task's own reference
    /// implementation actually agree with the written value this dropped?) needs the real body.
    /// It also writes one JSON event per literal where Derivation A's FIRST try disagreed with
    /// the written value, whatever the eventual outcome (chappy review 2026-12-20 07:32 (b)
    /// stage 1: a correlated-error study needs every input that actually produced a disagreement,
    /// not just the ones that survived to become a drop — a disagreement A2 happens to rescue is
    /// just as informative as one it doesn't, and rescues are the common case so far, so without
    /// this they were being thrown away unrecorded). This harvests real disagreement cases for
    /// free from every production run instead of needing more synthetic rem5 experiments.
    /// `output` is the real exam run already completed before this is called (generation's own
    /// pruning pass) — used to restrict dropping to literals whose test is ACTUALLY failing
    /// against the real candidate (chappy review 2026-12-20 11:26 (b)#2, over-deletion
    /// countermeasure): a literal that is not failing already has independent corroboration —
    /// the real execution agrees with what was written — so auditing it buys nothing and can
    /// only lose a correct test for free if the two derivations happen to share a correlated
    /// misreading. Live, 2026-12-20 (s-171 run2): `examiner_singleWordLineIsPaddedToWidth`
    /// (written "a    ", not failing against the reference implementation) was wrongly dropped
    /// because both derivations independently settled on the same wrong value ("a bb") — two
    /// agreeing derivations are not independent verification when their errors are correlated,
    /// and the fix is not a third retry (chappy explicitly rejected more retries as the answer)
    /// but never putting a non-failing, already-corroborated literal at risk in the first place.
    static func reverifyExpectations(tests: String, objective: String, before: String,
                                     visibleTests: [String: String], model: String, output: String,
                                     evidence: URL? = nil) async throws -> (String, [String: String]) {
        var dropped: [String: String] = [:]
        for (name, literals) in expectationLiterals(in: tests) {
            let body = testBody(name, in: tests)
            let failingExpressions = Set(expectationFailures(of: name, in: output).map { normalized($0.expression) })
            for literal in literals where failingExpressions.contains(normalized(literal.expression)) {
                let (expression, written) = (literal.expression, literal.written)
                // Only THIS literal is hidden; a function with several `#expect` lines would
                // otherwise leave the model guessing which `<hidden>` the question refers to
                // (see maskingOnlyThisExpectation's doc comment — found live in s-171).
                let masked = maskingOnlyThisExpectation(body, expression: expression, written: written)
                let firstTry = try await deriveValueOnce(expression: expression, masked: masked, objective: objective,
                                                         before: before, visibleTests: visibleTests, model: model)
                if normalized(firstTry) == normalized(written) { continue }
                // Genuinely a second opinion, not a replay of the first (see
                // reverificationSecondOpinionTemperature): a cold retry of the identical prompt
                // is not independent verification.
                let secondTry = try await deriveValueOnce(expression: expression, masked: masked, objective: objective,
                                                  before: before, visibleTests: visibleTests, model: model,
                                                  temperature: reverificationSecondOpinionTemperature)
                let secondTryAgreed = normalized(secondTry) == normalized(written)
                if let evidence {
                    let event: [String: Any] = ["testName": name, "expression": expression, "written": written,
                        "derivationAFirstTry": firstTry, "derivationASecondTry": secondTry,
                        "secondTryAgreedWithWritten": secondTryAgreed,
                        "finalOutcome": secondTryAgreed ? "keptAfterSecondOpinionAgreed" : "droppedAfterSecondOpinionAlsoDisagreed",
                        "maskedTestBody": masked, "model": model, "objective": objective,
                        "capturedAt": ISO8601DateFormatter().string(from: Date())]
                    let safeName = (name + "-" + expression).replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
                    try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys, .prettyPrinted])
                        .write(to: evidence.appendingPathComponent("examiner-reverification-disagreement-\(safeName.prefix(80)).json"))
                }
                guard secondTryAgreed else {
                    dropped[name] = "written \(written); independently derived \(secondTry.isEmpty ? "unclear" : secondTry)"
                    if let evidence {
                        try? testBody(name, in: tests).write(
                            to: evidence.appendingPathComponent("examiner-reverified-dropped-\(name).swift"),
                            atomically: true, encoding: .utf8)
                    }
                    break
                }
            }
        }
        guard !dropped.isEmpty else { return (tests, [:]) }
        return (removingTests(named: Set(dropped.keys), from: tests), dropped)
    }

    /// Drops the named `@Test` blocks entirely (reuses `prune`'s brace-depth block scan by
    /// converting each name to the line it starts on, so the two never drift apart).
    static func removingTests(named names: Set<String>, from tests: String) -> String {
        let lines = names.compactMap { name -> Int? in
            guard let range = tests.range(of: "func \(name)(") else { return nil }
            return tests[..<range.lowerBound].filter { $0 == "\n" }.count + 1
        }
        return prune(tests, errorLines: Set(lines)).0
    }

    static func failureDetail(_ name: String, in output: String) -> String {
        let lines = output.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.contains("Test \(name)()") && $0.contains("recorded an issue") }) else {
            return lines.filter { $0.contains(name) }.prefix(3).joined(separator: "\n")
        }
        return lines[start..<min(lines.count, start + 8)].joined(separator: "\n")
    }
}

import Foundation
import HarnessCore
import HarnessExecution

/// Writing, pruning and reading the examiner's tests, and the blind recheck's comparison (split out of
/// BatchExaminerStage.swift, 2026-10-18).
extension BatchExaminerStage {
    /// Top-level `private` / `fileprivate` declarations of a test file become internal, so another test file can call them —
    /// except names the examiner file declares itself (an internal and a file-private `loc` in one module do not compile).
    static func openingPrivateHelpers(_ text: String, except names: Set<String> = []) -> String {
        text.components(separatedBy: "\n").map { line in
            guard let name = topLevelNames(line).first, !names.contains(name) else { return line }
            return line.replacingOccurrences(of: #"^(private|fileprivate) "#, with: "", options: .regularExpression)
        }.joined(separator: "\n")
    }

    /// Names of top-level `func` / `let` / `var` / type declarations (no indentation), with or without an access modifier.
    static func topLevelNames(_ text: String) -> Set<String> {
        Set(SecondCandidate.matches(#"(?m)^(?:(?:private|fileprivate|internal|public) )?(?:(?:static|final) )*(?:func|let|var|struct|enum|class|typealias) (\w+)"#, in: text))
    }

    /// Prefixes `@Test` functions with `examiner_` so they cannot collide with the package's tests. Helper functions keep
    /// their names (renaming every `func` broke their call sites: c2-18 "cannot find 'makeClaim'", all tests dropped).
    static func prefixingTestFunctions(_ source: String) -> String {
        source.replacingOccurrences(of: #"(@Test[^\n]*\n?\s*func )(\w+)\("#, with: "$1examiner_$2(", options: .regularExpression)
    }

    /// Removes every `@Test` function whose body contains one of the 1-based error lines.
    static func prune(_ tests: String, errorLines: Set<Int>) -> (String, [String]) {
        let lines = tests.components(separatedBy: "\n")
        var keep = Array(repeating: true, count: lines.count), removed: [String] = [], i = 0
        while i < lines.count {
            guard lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("@Test") else { i += 1; continue }
            var j = i, depth = 0, opened = false
            while j < lines.count {
                depth += lines[j].filter { $0 == "{" }.count - lines[j].filter { $0 == "}" }.count
                opened = opened || lines[j].contains("{")
                if opened && depth <= 0 { break }
                j += 1
            }
            if errorLines.contains(where: { (i + 1)...(j + 1) ~= $0 }) {
                for k in i..<min(j + 1, lines.count) { keep[k] = false }
                removed.append(SecondCandidate.matches(#"func (\w+)"#, in: lines[i...min(i + 1, lines.count - 1)].joined(separator: " ")).first ?? "line\(i + 1)")
            }
            i = j + 1
        }
        return (zip(lines, keep).filter(\.1).map(\.0).joined(separator: "\n"), removed)
    }

    static func testBody(_ name: String, in tests: String) -> String {
        guard let range = tests.range(of: "func \(name)(") else { return name }
        let start = tests[..<range.lowerBound].range(of: "@Test", options: .backwards)?.lowerBound ?? range.lowerBound
        var depth = 0, opened = false, end = tests.endIndex
        for index in tests[range.lowerBound...].indices {
            if tests[index] == "{" { depth += 1; opened = true }
            if tests[index] == "}" { depth -= 1; if opened && depth == 0 { end = tests.index(after: index); break } }
        }
        return String(tests[start..<end])
    }

    struct ExpectationFailure: Equatable {
        let expression: String; let expected: String; let actual: String
    }

    /// Failed `#expect(a == b)` of one test in the Swift Testing output: the expression `a`, the expected `b` and the value
    /// `a` had ("throws" when it threw).
    static func expectationFailures(of name: String, in output: String) -> [ExpectationFailure] {
        let lines = output.components(separatedBy: "\n")
        var failures: [ExpectationFailure] = []
        for (index, line) in lines.enumerated() where line.contains("Test \(name)()") && line.contains("recorded an issue") {
            guard let match = SecondCandidate.matches(#"Expectation failed: (?:try )?(.+?) == (.+)$"#, in: line).first,
                  let expected = SecondCandidate.matches(#"Expectation failed: (?:try )?.+? == (.+)$"#, in: line).first else { continue }
            let expression = match.trimmingCharacters(in: .whitespaces)
            let block = lines[(index + 1)..<min(lines.count, index + 8)].prefix { !$0.contains("Test examiner_") }
            if block.contains(where: { $0.contains("Caught error") || $0.contains("<not evaluated>") }) {
                failures.append(.init(expression: expression, expected: expected.trimmingCharacters(in: .whitespaces), actual: "throws"))
                continue
            }
            // The ↳ line that evaluates the left side alone, not the whole comparison.
            for detail in block {
                guard let arrow = detail.range(of: " → "), let mark = detail.range(of: "↳") else { continue }
                let key = detail[mark.upperBound..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: #"^try "#, with: "", options: .regularExpression)
                guard !key.contains(" == "), normalized(key) == normalized(expression) else { continue }
                failures.append(.init(expression: expression, expected: expected.trimmingCharacters(in: .whitespaces),
                                      actual: String(detail[arrow.upperBound...]).trimmingCharacters(in: .whitespaces)))
                break
            }
        }
        return failures
    }

    /// The test with every `#expect(a == b)` turned into `#expect(a == <hidden>)`.
    static func maskingExpectations(_ body: String) -> String {
        body.replacingOccurrences(of: #"(?m)(#expect\((?:try )?.+?) == .+?\)\s*$"#, with: "$1 == <hidden>)", options: .regularExpression)
    }

    /// Masks only the one `#expect(expression == written)` currently being independently derived;
    /// every OTHER expectation in the same function keeps its real written value visible. Found
    /// live (2026-12-20, s-171's batch15 fixed-HEAD regression): `examiner_extraSpaceDistributionLeftFirst`
    /// has two `#expect` lines in one function; `maskingExpectations` hides both at once, and asked
    /// to derive "result" (a `[String]`), Derivation A answered "5" — the OTHER line's hidden
    /// `Array(result[0]).count` — because nothing in the masked body disambiguated which `<hidden>`
    /// the question's expression text referred to. reverifyExpectations then wrongly dropped a
    /// correct expectation on both tries. The same multi-`<hidden>` ambiguity reaches the main
    /// blind recheck too (`BatchExaminerStage.swift`'s per-failure loop), not just reverification,
    /// since both call `deriveValueOnce` once per expectation against a body that masks every
    /// expectation in the function at once. Revealing every value except the one in question
    /// removes the ambiguity with no loss of independence (the other expectations are each
    /// independently (re)derived on their own turn; nothing about THIS derivation needs them
    /// hidden too). Falls back to `maskingExpectations`'s mask-everything behavior if no line
    /// matches `expression`/`written` exactly, rather than silently deriving against an unmasked
    /// test (which would leak the very value being checked).
    static func maskingOnlyThisExpectation(_ body: String, expression: String, written: String) -> String {
        let pattern = #"(?m)^(\s*#expect\((?:try )?)(.+?) == (.+?)(\)\s*)$"#
        var targeted = false
        let lines = body.components(separatedBy: "\n").map { line -> String in
            let groups = SecondCandidate.matchGroups(pattern, in: line)
            guard let group = groups.first, group.count == 4, !targeted,
                  normalized(group[1]) == normalized(expression), normalized(group[2]) == normalized(written)
            else { return line }
            targeted = true
            return group[0] + group[1] + " == <hidden>" + group[3]
        }
        guard targeted else { return maskingExpectations(body) }
        return lines.joined(separator: "\n")
    }

    /// code_wrong: the blind value is the test's expectation and not what the new code returned; test_wrong: the reverse.
    static func blindVerdict(value: String, expected: String, actual: String) -> String {
        guard !value.isEmpty else { return "unclear" }
        let (v, e, a) = (normalized(value), normalized(expected), normalized(actual))
        if v == e && v != a { return "code_wrong" }
        if v == a && v != e { return "test_wrong" }
        return fieldwiseVerdict(value: value, expected: expected, actual: actual)
    }

    /// Whole values compared field by field (#46, 2026-10-12): the blind answer to a struct often differs from the test's
    /// literal only in how it is written (a field left out, `TMEntry` for `TransMemory.TMEntry`, `"acme"` for
    /// `Optional("acme")`), and c2-15's right answer (score 75, not 99) came back unclear. Only the fields where the expected
    /// and the actual value differ count; the answer must give at least half of them and agree with one side on all it gives.
    /// On the past rechecks it changed one unclear verdict (to test_wrong) and raised no new alarm.
    static func fieldwiseVerdict(value: String, expected: String, actual: String) -> String {
        func fields(_ text: String) -> [String: String] {
            let clean = text.replacingOccurrences(of: #"\b[A-Z]\w*\.(?=[A-Z])"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"Optional\((.*?)\)"#, with: "$1", options: .regularExpression)
            var out: [String: String] = [:]
            for match in SecondCandidate.matchGroups(#"(\w+):\s*("(?:[^"\\]|\\.)*"|[^,()\[\]]+)"#, in: clean) where match.count == 2 {
                out[match[0]] = match[1].trimmingCharacters(in: .whitespaces)
            }
            return out
        }
        let (v, e, a) = (fields(value), fields(expected), fields(actual))
        let differing = e.keys.filter { a[$0] != nil && e[$0] != a[$0] }
        let present = differing.filter { v[$0] != nil }
        guard !differing.isEmpty, present.count >= max(1, differing.count / 2) else { return "unclear" }
        if present.allSatisfy({ v[$0] == e[$0] }) { return "code_wrong" }
        if present.allSatisfy({ v[$0] == a[$0] }) { return "test_wrong" }
        return "unclear"
    }

    /// The 要確認 line in the user's words (2026-10-09: "payouts.map(\\.withholding): 期待 [5, 4]" means nothing to someone
    /// who does not read code). The model only names the situation and the value; the two numbers are the measured ones.
    /// Without its words, the expression is shown as before.
    static func plainExample(answer: String, failure: ExpectationFailure) -> String {
        let field = { (name: String) in
            SecondCandidate.matches("(?m)^\\s*\\**\(name):\\**\\s*(.+?)\\s*$", in: answer).last?
                .trimmingCharacters(in: CharacterSet(charactersIn: "` ")) ?? ""
        }
        let (situation, quantity) = (field("CASE"), field("WHAT"))
        let readable = { (value: String) in value == "throws" ? "エラー" : value.replacingOccurrences(of: "#\"", with: "\"")
            .replacingOccurrences(of: "\"#", with: "\"") }
        guard !situation.isEmpty, !quantity.isEmpty, !situation.contains("("), !quantity.contains("(") else {
            return "\(failure.expression): 依頼から計算すると \(readable(failure.expected))、今回の修正では \(readable(failure.actual))"
        }
        let trimmed = situation.hasSuffix("。") ? String(situation.dropLast()) : situation
        return "\(trimmed) → \(quantity)が、依頼から計算すると「\(readable(failure.expected))」、今回の修正では「\(readable(failure.actual))」"
    }

    /// Same value, same text: raw-string quotes, spaces, digit separators (5_000) and a trailing ` }` / `)` left over from the
    /// #expect line (c2-09 "9_900 }") do not count.
    /// The compact format the examiner writes (backlog #33); the harness turns each block into a Swift test.
    static let compactFormat = """
    Do NOT write Swift test code. First, before any test block, write exactly these lines (no other text before the blocks):
    ASSUMPTION: <a dangerous assumption a developer could make about this request>
    COUNTEREXAMPLE: <one concrete input that would expose that assumption>
    (repeat for 3 assumptions in total; the blocks below must cover each counterexample)
    Then write each test as a short block, in this exact format:
    ### <testNameInCamelCase>
    aspect: a|b|c|d
    setup: <one Swift statement, optional; repeat the line for more statements>
    call: <one Swift expression that produces the observed value>
    then exactly ONE of these lines:
    expect: <a Swift expression for the value the request requires>
    property: <a Swift boolean expression about `result` that the request requires, e.g. result >= 0>
    throws: yes   (input that must be rejected with an error)
    invariant: <a Swift boolean expression about `input` and `result` that must hold for EVERY input, e.g. \
    result.isEmpty || result.hasPrefix(input)>   (the call: line then uses `input`, and you add seed: lines)
    seed: <one Swift expression for `input`; repeat for more seeds>   (only with invariant:)
    rejects: yes   (only with invariant:, when throwing an error also satisfies the rule)
    With property: or invariant:, add one more line: rule: <the same rule in Japanese, one short sentence without code, \
    e.g. 介助者の無料券を含む8枚の注文では団体割引にならない>
    Include at least TWO invariant: blocks when the API allows it: one preservation/round-trip rule (what of the input \
    survives in the result, or that applying the operation again changes nothing) and one boundary rule (what must \
    hold at the positions the request names: leading, trailing, empty, maximum, minimum). State the rule, never an \
    expected value: the harness mutates each literal seed to the boundary inputs (empty, leading/trailing/doubled \
    separators, neighbours) and checks the rule on all of them, so the rule must hold for those inputs too — guard it \
    to exactly the inputs the rule talks about (e.g. `input.isEmpty || ...`, `!input.hasPrefix(".") || ...`) or add \
    rejects: yes where the request allows rejection. An unguarded equality over every mutated input is usually wrong: \
    the mutations deliberately leave the case the rule states (empty, doubled separators, surrounding spaces).
    Make each call produce ONE field, number, flag or label the request talks about (e.g. `quote(for: order)?.total`, \
    `match(a, b)?.isExact`, `report.rows.map(\\.label)`), not a whole struct. Expect nil or an empty result only \
    when the request or the code says there is none; "as before" means the old behaviour, not no result.
    """

    /// Swift Testing source for the compact blocks, the kind of each test (expect / property / throws) and each property's
    /// rule. A literal check reads the value first (`let observed`): with `try` inside #expect, Swift Testing does not show
    /// the observed value and the blind recheck needs it.
    static func compactTests(_ response: String, module: String) -> (String, [String: String], [String: String]) {
        var tests: [String] = [], kinds: [String: String] = [:], rules: [String: String] = [:]
        for block in response.components(separatedBy: "###").dropFirst() {
            let lines = block.components(separatedBy: "\n")
            let base = lines[0].filter { $0.isLetter || $0.isNumber || $0 == "_" }
            guard !base.isEmpty else { continue }
            let name = "examiner_" + base
            var setup: [String] = [], seeds: [String] = [], fields: [String: String] = [:]
            for line in lines.dropFirst() {
                let trimmed = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
                guard let colon = trimmed.firstIndex(of: ":") else { continue }
                let key = String(trimmed[..<colon])
                let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: " `"))
                guard ["aspect", "setup", "call", "expect", "property", "throws", "rule", "invariant", "seed", "rejects"]
                    .contains(key), !value.isEmpty else { continue }
                if key == "setup" { setup.append(value) } else if key == "seed" { seeds.append(value) } else { fields[key] = value }
            }
            // The model often writes a rule about `result` under expect: (c2-09); it is a property.
            if let expect = fields["expect"], expect.range(of: #"(?<![\w.])result\b"#, options: .regularExpression) != nil {
                fields["property"] = expect; fields["expect"] = nil
            }
            guard let call = fields["call"], !kinds.keys.contains(name) else { continue }
            var body = setup.map { "    " + $0 + "\n" }.joined()
            if let invariant = fields["invariant"], !seeds.isEmpty {
                // The harness owns the inputs: literal seeds are mutated to the boundary
                // positions, so a rule is checked where neither planner nor examiner
                // thought to look (2026-12-17, s-53 trailing dot).
                let inputs = seeds.flatMap { mutatedInputs(seed: $0) }
                let rejects = fields["rejects"]?.lowercased().hasPrefix("y") == true
                body += "    for input in [\(inputs.joined(separator: ", "))] {\n"
                    + "        do {\n"
                    + "            let result = try (\(call))\n"
                    + "            #expect(\(invariant), \"invariant violated for input \\(input): result \\(result)\")\n"
                    + "        } catch {\n"
                    + "            #expect(\(rejects), \"threw for input \\(input): \\(error)\")\n"
                    + "        }\n    }\n"
                kinds[name] = "invariant"
                rules[name] = fields["rule"].flatMap { $0.contains("result") || $0.contains("input") ? nil : $0 } ?? invariant
            } else if fields["throws"]?.lowercased().hasPrefix("y") == true {
                body += "    #expect(throws: (any Error).self) { _ = try \(call) }\n"; kinds[name] = "throws"
            } else if let property = fields["property"] {
                // The card shows the rule in Japanese when the examiner gave one (c2-09 showed `result.systemFee == 8 * 330`).
                body += "    let result = try (\(call))\n    #expect(\(property))\n"; kinds[name] = "property"
                rules[name] = fields["rule"].flatMap { $0.contains("result") ? nil : $0 } ?? property
            } else if let expect = fields["expect"] {
                body += "    let observed = try (\(call))\n    #expect(observed == \(expect))\n"; kinds[name] = "expect"
            } else { continue }
            tests.append("@Test func \(name)() throws {\n\(body)}\n")
        }
        return ("import Foundation\nimport Testing\n@testable import \(module)\n\n" + tests.joined(separator: "\n"), kinds, rules)
    }

    /// The aspect (a, b, c or d) of each compact block, by test name.
    static func compactAspects(_ response: String) -> [String: String] {
        var aspects: [String: String] = [:]
        for block in response.components(separatedBy: "###").dropFirst() {
            let lines = block.components(separatedBy: "\n")
            let base = lines[0].filter { $0.isLetter || $0.isNumber || $0 == "_" }
            guard !base.isEmpty, let line = lines.first(where: { $0.replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespaces).hasPrefix("aspect:") }) else { continue }
            aspects["examiner_" + base] = line.replacingOccurrences(of: "**", with: "").components(separatedBy: ":")[1]
                .trimmingCharacters(in: .whitespaces).lowercased().prefix(1).description
        }
        return aspects
    }

    static func normalized(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespaces)
        while value.last == "}" { value.removeLast(); value = value.trimmingCharacters(in: .whitespaces) }
        // (1) from the compact format; an unbalanced ) left over from the #expect line
        while value.hasPrefix("("), value.hasSuffix(")"), value.filter({ $0 == "(" }).count == value.filter({ $0 == ")" }).count {
            value = String(value.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        if value.filter({ $0 == ")" }).count > value.filter({ $0 == "(" }).count, value.last == ")" { value.removeLast() }
        let unrawed = value.replacingOccurrences(of: #"(?<=\d)_(?=\d)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "#\"", with: "\"").replacingOccurrences(of: "\"#", with: "\"")
        // Whitespace inside a string literal is part of the value (2026-12-19 batch 15 s-171:
        // expected and actual differed only in how spaces were distributed, and stripping every
        // space made them identical, so the blind recheck could only ever say unclear).
        var out = "", inString = false, escaped = false
        for character in unrawed {
            if inString {
                out.append(character)
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
            } else if character == "\"" {
                inString = true; out.append(character)
            } else if !character.isWhitespace {
                out.append(character)
            }
        }
        return numericBoundValue(out) ?? out
    }

    /// The decimal value of a named integer bound (`Int.max`, `UInt8.min`, …), or nil for anything else. A written
    /// expectation and an independently derived one often spell the same number differently (2026-12-22 Stage 4,
    /// s-210: the card wrote `Int.max`, the blind rederivation answered `9223372036854775807`; the plain string
    /// compare called the match "unclear" and a correct, derivation-confirmed test was dropped by reverification).
    /// Comparing values, not spellings, keeps it. A bare `Int.max` with nothing to compare against still normalizes
    /// to itself, so two different bounds (`Int.max` vs `Int.min`) are never conflated.
    private static func numericBoundValue(_ text: String) -> String? {
        let bounds: [String: String] = [
            "Int.max": "9223372036854775807", "Int.min": "-9223372036854775808",
            "Int64.max": "9223372036854775807", "Int64.min": "-9223372036854775808",
            "Int32.max": "2147483647", "Int32.min": "-2147483648",
            "Int16.max": "32767", "Int16.min": "-32768",
            "Int8.max": "127", "Int8.min": "-128",
            "UInt.max": "18446744073709551615", "UInt.min": "0",
            "UInt64.max": "18446744073709551615", "UInt64.min": "0",
            "UInt32.max": "4294967295", "UInt32.min": "0",
            "UInt16.max": "65535", "UInt16.min": "0",
            "UInt8.max": "255", "UInt8.min": "0",
        ]
        return bounds[text]
    }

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

    /// True once Swift Testing printed its closing "Test run with N tests …" line: every test ran.
    static func reachedEnd(_ output: String) -> Bool {
        !SecondCandidate.matches(#"(Test run with \d+ tests?)"#, in: output).isEmpty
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

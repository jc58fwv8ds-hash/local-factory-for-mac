import Foundation
import Testing
@testable import TaskOrchestrator

struct BatchExaminerStageTests {
    let tests = "import Testing\n@Test func examiner_a() {\n    #expect(1 == 1)\n}\n\n@Test func examiner_b() {\n    broken()\n}\n@Test func examiner_c() { #expect(true) }\n"

    @Test func onlyTheTestFunctionWithACompileErrorIsDropped() {
        let (kept, removed) = BatchExaminerStage.prune(tests, errorLines: [7])
        #expect(removed == ["examiner_b"])
        #expect(kept.contains("examiner_a") && kept.contains("examiner_c") && !kept.contains("broken"))
        #expect(BatchExaminerStage.prune(tests, errorLines: [1]).1.isEmpty)   // an error outside any test removes nothing
    }

    @Test func testBodyAndFailureDetailAreExtractedByName() {
        #expect(BatchExaminerStage.testBody("examiner_b", in: tests) == "@Test func examiner_b() {\n    broken()\n}")
        let output = "◇ Test examiner_a() started.\n✘ Test examiner_a() recorded an issue at X.swift:3:5: Expectation failed: 1 == 2\n↳ 1 → 1\n"
        #expect(BatchExaminerStage.failureDetail("examiner_a", in: output).contains("Expectation failed: 1 == 2"))
    }

    @Test func removingNamedTestsDropsOnlyThoseBlocksWholeAndLeavesTheRest() {
        let removed = BatchExaminerStage.removingTests(named: ["examiner_b"], from: tests)
        #expect(!removed.contains("broken") && !removed.contains("examiner_b"))
        #expect(removed.contains("examiner_a") && removed.contains("examiner_c"))
        #expect(BatchExaminerStage.removingTests(named: ["examiner_nonexistent"], from: tests) == tests)
    }

    /// 2026-12-19 s-171 remeasure: a free-form Swift-fallback test bundled one correct and one
    /// wrong expectation in the SAME function; the extraction must see both lines, by name,
    /// regardless of format (no `call:`/`expect:` compact fields here at all).
    @Test func expectationLiteralsFindsEveryExpectLineEvenSeveralPerFunctionAndSkipsNonEqualityOnes() {
        let swiftFallback = """
        @Test func examiner_justifyLongWordNotSplit() {
            #expect(justify(["abcdefghij", "bb"], width: 5) == ["abcdefghij", "bb"])
            #expect(justify(["ab", "cdefgh"], width: 5) == ["ab", "cdefgh"])
        }
        @Test func examiner_rule() {
            let result = try (f())
            #expect(result >= 0)
        }
        """
        let found = Dictionary(uniqueKeysWithValues: BatchExaminerStage.expectationLiterals(in: swiftFallback))
        #expect(found.keys.sorted() == ["examiner_justifyLongWordNotSplit"])   // no bare == in examiner_rule
        let literals = found["examiner_justifyLongWordNotSplit"] ?? []
        #expect(literals.count == 2)
        #expect(literals[0].expression == #"justify(["abcdefghij", "bb"], width: 5)"#)
        #expect(literals[0].written == #"["abcdefghij", "bb"]"#)
        #expect(literals[1].written == #"["ab", "cdefgh"]"#)
    }

    /// 2026-12-19 batch15 regression, s-167 live: an invariant block's #expect call has a
    /// ternary with its OWN nested `==` plus a second (message) argument — not a bare equality
    /// at all. A flat line-anchored regex misread it as `a == b`, which would have dropped the
    /// invariant test entirely as an unrelated side effect of reverification.
    @Test func ternaryInsideAnInvariantMessageExpectIsNotMistakenForABareEquality() {
        let invariant = """
        @Test func examiner_CanFulfillOrderTotalInvariant() throws {
            for input in [[(name: "apple", price: 100, quantity: 3)]] {
                do {
                    let result = try (orderTotal(items: input))
                    #expect(input.allSatisfy({ $0.price > 0 }) ? result == input.reduce(0) { $0 + $1.price } : result <= 0, "invariant violated for input \\(input): result \\(result)")
                } catch {
                    #expect(false, "threw for input \\(input): \\(error)")
                }
            }
        }
        """
        #expect(BatchExaminerStage.expectationLiterals(in: invariant).isEmpty)
    }

    @Test func splitBareEqualityRejectsATopLevelCommaButAcceptsNestedOnes() {
        #expect(BatchExaminerStage.splitBareEquality("observed == 0") != nil)
        #expect(BatchExaminerStage.splitBareEquality(#"observed == ["a", "b"]"#) != nil)
        #expect(BatchExaminerStage.splitBareEquality(#"cond, "message with == inside""#) == nil)
        #expect(BatchExaminerStage.splitBareEquality("result >= 0") == nil)
    }

    @Test func privateTopLevelHelpersOfVisibleTestsAreOpenedButNestedOnesStay() {
        let source = "private func loc(_ s: String) -> Int { 1 }\nfileprivate let sample = 2\nprivate struct Fixture {\n    private var x = 1\n}\n"
        #expect(BatchExaminerStage.openingPrivateHelpers(source)
                == "func loc(_ s: String) -> Int { 1 }\nlet sample = 2\nstruct Fixture {\n    private var x = 1\n}\n")
    }

    @Test func helpersTheExaminerRedefinesStayPrivate() {
        let visible = "private func loc(_ s: String) -> Int { 1 }\nprivate let sample = 2\n"
        let examiner = "import Testing\nprivate func loc(_ s: String) -> Int { 2 }\n@Test func examiner_a() { #expect(sample == 2) }\n"
        #expect(BatchExaminerStage.topLevelNames(examiner) == ["loc"])
        #expect(BatchExaminerStage.openingPrivateHelpers(visible, except: BatchExaminerStage.topLevelNames(examiner))
                == "private func loc(_ s: String) -> Int { 1 }\nlet sample = 2\n")
    }

    @Test func onlyTestFunctionsArePrefixedSoHelperCallsStillResolve() {
        let source = "private func makeClaim(_ m: Int) -> Int { m }\n@Test func threeHits() { #expect(makeClaim(1) == 1) }\n@Test(\"named\")\nfunc window() {}\n"
        #expect(BatchExaminerStage.prefixingTestFunctions(source)
                == "private func makeClaim(_ m: Int) -> Int { m }\n@Test func examiner_threeHits() { #expect(makeClaim(1) == 1) }\n@Test(\"named\")\nfunc examiner_window() {}\n")
    }

    /// Blind recomputation (2026-10-09): the failed expectation is read from the real Swift Testing output (c2-19, c1-02).
    @Test func expectationFailuresGiveTheExpressionTheExpectedAndTheActualValue() {
        let output = """
        ◇ Test examiner_minutes() started.
        ✘ Test examiner_minutes() recorded an issue at ExaminerScenarioTests.swift:9:5: Expectation failed: scheduler.minutes(for: turf, weather: withRain) == 12
        ↳ scheduler.minutes(for: turf, weather: withRain) == 12 → false
        ↳   scheduler.minutes(for: turf, weather: withRain) → 8
        ✘ Test examiner_csv() recorded an issue at ExaminerScenarioTests.swift:3:5: Expectation failed: try PriceListCSV.fields(of: "a", separator: ";") == ["a"]
        ↳ try PriceListCSV.fields(of: "a", separator: ";") == ["a"] → <not evaluated>
        Caught error: .unterminatedQuote(field: 0)
        """
        #expect(BatchExaminerStage.expectationFailures(of: "examiner_minutes", in: output)
            == [.init(expression: "scheduler.minutes(for: turf, weather: withRain)", expected: "12", actual: "8")])
        #expect(BatchExaminerStage.expectationFailures(of: "examiner_csv", in: output).first?.actual == "throws")
    }

    @Test func expectedValuesAreHiddenAndTheVerdictComesFromTheBlindValue() {
        let body = "@Test func examiner_x() {\n    let p = f()\n    #expect(p.gross == [50, 49])\n    #expect(try g(1) == 5)\n}"
        #expect(BatchExaminerStage.maskingExpectations(body)
            == "@Test func examiner_x() {\n    let p = f()\n    #expect(p.gross == <hidden>)\n    #expect(try g(1) == <hidden>)\n}")
        #expect(BatchExaminerStage.blindVerdict(value: "12", expected: "12", actual: "8") == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "8", expected: "12", actual: "8") == "test_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "10", expected: "12", actual: "8") == "unclear")
        #expect(BatchExaminerStage.blindVerdict(value: "", expected: "12", actual: "8") == "unclear")
        #expect(BatchExaminerStage.blindVerdict(value: #"[ "a" ]"#, expected: ##"[#"a"#]"##, actual: "[]") == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "5000", expected: "5_000", actual: "2500") == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "9900", expected: "9_900 }", actual: "throws") == "code_wrong")
        // 2026-12-22 Stage 4 (s-210): the written expectation was `Int.max`, the independent derivation answered the
        // same value spelled out as a decimal literal; the string comparison alone called it "unclear" and a real,
        // correct test was dropped by reverification (eval/unseen-stage4-20261222/RESULTS.md「値の比較が書き方の
        //違いを区別してしまう」). Recognizing the written form's numeric value keeps this one.
        #expect(BatchExaminerStage.blindVerdict(value: "9223372036854775807", expected: "Int.max", actual: "0") == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "Int.max", expected: "9223372036854775807", actual: "0") == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "-9223372036854775808", expected: "Int.min", actual: "0") == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "4294967295", expected: "UInt32.max", actual: "0") == "code_wrong")
        // A plain non-numeric member access must not be swept up as "numerically equal to everything".
        #expect(BatchExaminerStage.blindVerdict(value: "Int.max", expected: "Int.min", actual: "0") == "unclear")
        // Spaces inside string literals are the value itself (s-171 paragraph spacing):
        // stripping them made expected and actual identical and forced unclear.
        #expect(BatchExaminerStage.blindVerdict(value: #"["a  b", "c d"]"#, expected: #"["a  b", "c d"]"#,
                                                actual: #"["a b", "c  d"]"#) == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: #"[ "a  b" ]"#, expected: #"["a  b"]"#,
                                                actual: #"["a b"]"#) == "code_wrong")
    }

    /// 2026-12-20, found live in s-171's batch15 fixed-HEAD regression: `maskingExpectations`
    /// hides every `#expect` in a function at once, so asking Derivation A for "result" with
    /// `Array(result[0]).count`'s value ALSO hidden on the next line left it answering the
    /// other line's count instead -- reverifyExpectations then wrongly dropped a correct
    /// expectation. `maskingOnlyThisExpectation` must hide only the one literal being derived.
    @Test func onlyTheTargetedExpectationIsHiddenWhileOthersKeepTheirRealValue() {
        let body = "@Test func examiner_extraSpaceDistributionLeftFirst() {\n"
            + "    let result = justify([\"a\", \"b\", \"c\", \"d\"], width: 5)\n"
            + "    #expect(result == [\"a b c\", \"d\"])\n"
            + "    #expect(Array(result[0]).count == 5)\n}"
        #expect(BatchExaminerStage.maskingOnlyThisExpectation(body, expression: "result", written: "[\"a b c\", \"d\"]")
            == "@Test func examiner_extraSpaceDistributionLeftFirst() {\n"
                + "    let result = justify([\"a\", \"b\", \"c\", \"d\"], width: 5)\n"
                + "    #expect(result == <hidden>)\n"
                + "    #expect(Array(result[0]).count == 5)\n}")
        #expect(BatchExaminerStage.maskingOnlyThisExpectation(body, expression: "Array(result[0]).count", written: "5")
            == "@Test func examiner_extraSpaceDistributionLeftFirst() {\n"
                + "    let result = justify([\"a\", \"b\", \"c\", \"d\"], width: 5)\n"
                + "    #expect(result == [\"a b c\", \"d\"])\n"
                + "    #expect(Array(result[0]).count == <hidden>)\n}")
        // No matching line (a stale expression/written pair): falls back to hiding every
        // expectation rather than silently deriving against a fully-unmasked test.
        #expect(BatchExaminerStage.maskingOnlyThisExpectation(body, expression: "nope", written: "0")
            == BatchExaminerStage.maskingExpectations(body))
    }

    @Test func aCrashedExaminerRunIsIsolatedNotPassed() throws {
        let output = """
        ◇ Test examiner_a() started.
        ◇ Test examiner_b() started.
        ✔ Test examiner_a() passed after 0.001 seconds.
        Swift/StringLegacy.swift:31: Fatal error: Negative count not allowed
        """
        #expect(BatchExaminerStage.crashedExaminerTests(in: output) == ["examiner_b"])
        #expect(BatchExaminerStage.crashedExaminerTests(in: "✔ Test examiner_a() passed").isEmpty)
        let tests = "@Test func examiner_b() {\n    #expect(justify([\"aa\"], width: 0) == [])\n}"
        let synthetic = try #require(BatchExaminerStage.syntheticCrashFailure(name: "examiner_b", in: tests))
        let failures = BatchExaminerStage.expectationFailures(of: "examiner_b", in: synthetic)
        #expect(failures.first?.actual == "throws")
        #expect(failures.first?.expected == "[]")
    }

    /// 2026-12-22 Stage 4, rep3 s-209: the crash was the examiner's own test repeating a dictionary key
    /// (`Fatal error`), not anything the candidate's code did — the reference solution crashes on it too.
    /// Indicting it anyway would blame working code. No synthetic failure means no evidence either way.
    @Test func aCrashCausedByTheTestsOwnDuplicateKeyIsNotIndicted() {
        let tests = """
        @Test func examiner_c() {
            let rules = [
                "a": 1,
                "a": 2
            ]
            #expect(f(rules) == 3)
        }
        """
        #expect(BatchExaminerStage.syntheticCrashFailure(name: "examiner_c", in: tests) == nil)
    }

    /// 2026-12-25 mutation audit: `crashedExaminerTests` also treats a killing signal (not just a Swift trap) as a crash
    /// (s-171's own evidence, `swiftpm-testing-helper ... exited with unexpected signal code 5`) — dropping that half of
    /// the guard passed every existing test here, since none of them crash by signal instead of `Fatal error`.
    @Test func aSignalledExaminerRunIsIsolatedNotPassed() {
        let output = """
        ◇ Test examiner_a() started.
        ◇ Test examiner_b() started.
        ✔ Test examiner_a() passed after 0.001 seconds.
        error: Process '/path/swiftpm-testing-helper ...' exited with unexpected signal code 5
        """
        #expect(BatchExaminerStage.crashedExaminerTests(in: output) == ["examiner_b"])
    }

    /// 2026-12-23 (Stage 4): a run stopped at the time limit leaves no output, and nothing in it had failed.
    @Test func testsWithoutAResultAreUnfinishedOnlyWhenTheRunStoppedEarly() {
        let tests = "@Test func examiner_a() {}\n@Test func examiner_b() {}\n"
        let crashed = "✔ Test examiner_a() passed after 0.001 seconds.\nMeter.swift:3: Fatal error: Negative count not allowed"
        #expect(BatchExaminerStage.unfinishedExaminerTests(tests, in: "") == ["examiner_a", "examiner_b"])
        #expect(BatchExaminerStage.unfinishedExaminerTests(tests, in: crashed) == ["examiner_b"])
        // As recorded: SwiftPM's warning printed into a result line of a run that reached its end.
        let garbled = """
        ✔ Test examiner_a() passed after 0.001 seconds.
        ✔ Test examiner_bwarning: '--build-system native' has been deprecated and will be removed in a future release.
        () passed after 0.001 seconds.
        ✔ Test run with 2 tests in 0 suites passed after 0.013 seconds.
        """
        #expect(BatchExaminerStage.unfinishedExaminerTests(tests, in: garbled).isEmpty)
        #expect(BatchExaminerStage.brokenExaminerTests(["examiner_a", "examiner_b"], in: garbled).isEmpty)
    }

    @Test func aFixBreaksAPassingTestWhenItFailsOrTheRunStopsBeforeItsResult() {
        let passing = ["examiner_a", "examiner_b"]
        let failed = """
        ✔ Test examiner_a() passed after 0.001 seconds.
        ✘ Test examiner_b() recorded an issue at ExaminerScenarioTests.swift:9:5: Expectation failed: (observed → 10) == 9
        ✘ Test examiner_b() failed after 0.001 seconds with 1 issue.
        ✘ Test run with 2 tests in 0 suites failed after 0.002 seconds with 1 issue.
        """
        #expect(BatchExaminerStage.brokenExaminerTests(passing, in: failed) == ["examiner_b"])
        #expect(BatchExaminerStage.brokenExaminerTests(["examiner_a"], in: failed).isEmpty)
        #expect(BatchExaminerStage.brokenExaminerTests(passing, in: "✔ Test examiner_a() passed after 0.001 seconds.\nFatal error") == ["examiner_b"])
        #expect(BatchExaminerStage.brokenExaminerTests(passing, in: "") == passing)
    }

    @Test func theCautionNamesTheSituationInWordsWithTheMeasuredValues() {
        let failure = BatchExaminerStage.ExpectationFailure(expression: "payouts.map(\\.withholding)", expected: "[5, 4]", actual: "[5, 5]")
        let answer = "...\nCASE: 売上99円をAとBで半分ずつ分ける。\nWHAT: 各人の源泉徴収額\nVALUE: [5, 4]"
        #expect(BatchExaminerStage.plainExample(answer: answer, failure: failure)
            == "売上99円をAとBで半分ずつ分ける → 各人の源泉徴収額が、依頼から計算すると「[5, 4]」、今回の修正では「[5, 5]」")
        // Without the model's words (or with code in them) the expression is shown.
        #expect(BatchExaminerStage.plainExample(answer: "VALUE: [5, 4]", failure: failure).hasPrefix("payouts.map"))
        #expect(BatchExaminerStage.plainExample(answer: "CASE: split(99)\nWHAT: x\nVALUE: 1", failure: failure).hasPrefix("payouts.map"))
    }

    /// The compact format (2026-10-10): values first, rules as properties, `result` under expect: read as a rule.
    @Test func compactBlocksBecomeSwiftTestsWithTheirKinds() {
        let response = """
        ### graceBoundary
        aspect: a
        setup: let calc = FeeCalculator()
        call: calc.fee(forMinutes: 30)
        expect: 0
        ### noNegative
        call: calc.fee(forMinutes: -1)
        expect: result >= 0
        rule: 料金はマイナスにならない
        ### rejectsEmpty
        call: try Parser.parse("")
        throws: yes
        ### broken
        aspect: a
        """
        let (source, kinds, rules) = BatchExaminerStage.compactTests(response, module: "Parking")
        #expect(kinds == ["examiner_graceBoundary": "expect", "examiner_noNegative": "property", "examiner_rejectsEmpty": "throws"])
        #expect(rules == ["examiner_noNegative": "料金はマイナスにならない"])
        #expect(source.contains("@testable import Parking"))
        #expect(source.contains("    let calc = FeeCalculator()\n    let observed = try (calc.fee(forMinutes: 30))\n    #expect(observed == 0)"))
        #expect(source.contains("#expect(throws: (any Error).self) { _ = try try Parser.parse(\"\") }") || source.contains("_ = try Parser"))
        #expect(BatchExaminerStage.blindVerdict(value: "1", expected: "(1)", actual: "0") == "code_wrong")
        #expect(BatchExaminerStage.compactAspects(response) == ["examiner_graceBoundary": "a", "examiner_broken": "a"])
    }

    @Test func thePlansExamplesReachTheExaminerAndOldPlansAddNothing() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("record-\(UUID().uuidString).json")
        let record = BatchRunRecord(url: url, start: Date(), values: [:])
        #expect(BatchExaminerStage.planExamples(record) == "")
        record.append("coveragePlans", ["plan": ["requirements": [["requirement": "old", "example": "最初の例"]]]])
        record.append("coveragePlans", ["plan": ["requirements": [
            ["requirement": "送料", "example": "合計がちょうど5000円 → 送料0円"], ["requirement": "古い計画"], ["requirement": "空", "example": " "]]]])
        let text = BatchExaminerStage.planExamples(record)
        #expect(text.contains("- 合計がちょうど5000円 → 送料0円") && !text.contains("最初の例"))
        #expect(text.components(separatedBy: "\n- ").count == 2)
    }

    @Test func theCalculatorFindsOnlyTheWrongStep() {
        // c2-03 (2026-10-09): the one wrong alarm in 10 rested on 49 × 1021 = 49929.
        let working = #"""
        *   $50 \times 1021 = 51050$, $51050 / 10000 = 5.105$, integer division: **5**
        *   $49 \times 1021 = 49929$
        *   (20 + 9) / 10 = 29 / 10 = 2 pages; 25 / 10 + 1 = 2 + 1 = 3; 12_000 * 0.9 = 10,800; 7 × 3 = 21
        """#
        #expect(ArithmeticCheck.wrongSteps(in: working) == ["49 * 1021 = 50029"])
        #expect(ArithmeticCheck.wrongSteps(in: "10 / 4 = 2.5 and 10 / 4 = 2 and -3 + 5 = 2") == [])
        #expect(ArithmeticCheck.evaluate("(25 + 9) / 10", integerDivision: true) == 3)
        #expect(ArithmeticCheck.evaluate("2 * (3", integerDivision: false) == nil)
    }

    @Test func aStructAnswerIsComparedFieldByField() {
        // c2-15 (2026-10-11): the answer left out a field and the module name, but its score is the expected 75, not 99.
        let expected = #"Candidate(entry: TMEntry(id: 1, target: "3 個のファイルを3回削除しますか？", client: "acme"), baseScore: 75, score: 75, isNumberSubstituted: false)"#
        let actual = #"Candidate(entry: TransMemory.TMEntry(id: 1, target: "3 個のファイルを3回削除しますか？", client: Optional("acme"), previousSource: nil), baseScore: 99, score: 99, isNumberSubstituted: true)"#
        let answer = #"Candidate(entry: TMEntry(id: 1, target: "3 個のファイルを3回削除しますか？", client: "acme", previousSource: nil), baseScore: 75, score: 75)"#
        #expect(BatchExaminerStage.blindVerdict(value: answer, expected: expected, actual: actual) == "code_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: answer.replacingOccurrences(of: "75", with: "99"), expected: expected, actual: actual) == "test_wrong")
        #expect(BatchExaminerStage.blindVerdict(value: "Candidate(baseScore: 50, score: 50)", expected: expected, actual: actual) == "unclear")
        #expect(BatchExaminerStage.blindVerdict(value: "Candidate(id: 1)", expected: expected, actual: actual) == "unclear")
    }

    /// Invariant inputs are generated by the harness (2026-12-17, Sakana review): a
    /// string seed is mutated to the boundary positions, including the trailing
    /// separator neither planner nor examiner built a case for in s-53.
    @Test func literalSeedsAreMutatedToBoundaryInputs() {
        let inputs = BatchExaminerStage.mutatedInputs(seed: #""report.pdf""#)
        #expect(inputs.first == #""report.pdf""#)
        #expect(inputs.contains(#""""#))                 // empty
        #expect(inputs.contains(#"".report.pdf""#))      // leading separator
        #expect(inputs.contains(#""report.pdf.""#))      // trailing separator
        #expect(inputs.contains(#""report..pdf""#))      // doubled separator
        #expect(inputs.contains(#""REPORT.PDF""#))
        #expect(Set(inputs).count == inputs.count)
        #expect(BatchExaminerStage.mutatedInputs(seed: "5000") == ["5000", "0", "1", "-1", "5001", "4999", "-5000", "10000"])
        // Non-literal seeds pass through unchanged; interpolation is not mutated.
        #expect(BatchExaminerStage.mutatedInputs(seed: "makeOrder(total: 5000)") == ["makeOrder(total: 5000)"])
        #expect(BatchExaminerStage.mutatedInputs(seed: #""a\(b)c""#) == [#""a\(b)c""#])
        #expect(BatchExaminerStage.stringLiteralContent(#""a\"b""#) == "a\"b")
        #expect(BatchExaminerStage.swiftStringLiteral("a\"b\\c") == #""a\"b\\c""#)
    }

    @Test func invariantBlocksBecomeLoopsOverMutatedInputs() {
        let response = """
        ASSUMPTION: the last dot always starts an extension
        COUNTEREXAMPLE: a name ending in a dot
        ### keepsName
        aspect: a
        call: UniqueName.make(desired: input, existing: [input])
        invariant: input.isEmpty || result.hasPrefix(input) || result.contains(" (")
        seed: "report.pdf"
        rule: 元の名前が保たれる
        ### rejectsBad
        call: try Parser.parse(input)
        invariant: result.count >= 0
        seed: "a,b"
        rejects: yes
        rule: 件数はマイナスにならない
        """
        let (source, kinds, rules) = BatchExaminerStage.compactTests(response, module: "FileKit")
        #expect(kinds == ["examiner_keepsName": "invariant", "examiner_rejectsBad": "invariant"])
        #expect(rules["examiner_keepsName"] == "元の名前が保たれる")
        #expect(source.contains("for input in [\"report.pdf\", \"\", \".report.pdf\", \"report.pdf.\""))
        #expect(source.contains("#expect(input.isEmpty || result.hasPrefix(input)"))
        #expect(source.contains("#expect(false, \"threw for input"))
        #expect(source.contains("#expect(true, \"threw for input"))
        #expect(BatchExaminerStage.assumptions(response)
                == ["ASSUMPTION: the last dot always starts an extension", "COUNTEREXAMPLE: a name ending in a dot"])
        #expect(BatchExaminerStage.invariantVerdict("...\nVERDICT: RULE_REQUIRED") == "invariant_confirmed")
        #expect(BatchExaminerStage.invariantVerdict("VERDICT: RULE_NOT_REQUIRED") == "invariant_not_required")
        #expect(BatchExaminerStage.invariantVerdict("maybe") == "unclear")
        #expect(BatchExaminerStage.examinerTemperature > BatchExaminerStage.recheckTemperature)
        // The confirmation sees every measured violation, not only the first (s-53).
        let output = "↳ invariant violated for input : result \n↳ invariant violated for input ..a: result . (1).a\n↳ invariant violated for input ..a: result . (1).a"
        #expect(BatchExaminerStage.invariantViolations(of: "examiner_x", in: output)
                == ["invariant violated for input : result", "invariant violated for input ..a: result . (1).a"])
    }

    /// chappy review 2026-12-20 11:26 (b): the s-171 live false positive, frozen as a regression.
    /// `examiner_justifyAllWordsPreservedInOrder` compared results after a single-pass
    /// `.replacingOccurrences(of: "  ", with: " ")`, which does not fully collapse 3+ run-together
    /// spaces -- the rule (word order preserved) WAS required, but the reported violation was an
    /// artifact of that broken comparison, not a real defect in `justify()`. Before this fix, a
    /// required rule alone reached "invariant_confirmed" and escalated to the builder. After this
    /// fix, the independent violation recheck must be able to veto it: required-but-not-
    /// independently-confirmed must land on "modelOnlyConfirmed", never on the status
    /// ("independentlyConfirmed") that BatchExaminerStage.swift appends to `confirmed`.
    @Test func invariantRequiredAloneNeverEscalatesWithoutIndependentViolationConfirmation() {
        #expect(BatchExaminerStage.invariantViolationVerdict("...\nVERDICT: ACTUALLY_VIOLATED") == "violation_confirmed")
        #expect(BatchExaminerStage.invariantViolationVerdict("VERDICT: NOT_ACTUALLY_VIOLATED") == "violation_not_confirmed")
        #expect(BatchExaminerStage.invariantViolationVerdict("maybe") == "unclear")

        // s-171 itself: rule required, but the independent recheck (blind to the examiner's own
        // comparison code) correctly judges the words are in fact still in order.
        #expect(BatchExaminerStage.combinedInvariantStatus(ruleVerdict: "invariant_confirmed",
                                                            violationVerdict: "violation_not_confirmed") == "modelOnlyConfirmed")
        // Only this combination may escalate.
        #expect(BatchExaminerStage.combinedInvariantStatus(ruleVerdict: "invariant_confirmed",
                                                            violationVerdict: "violation_confirmed") == "independentlyConfirmed")
        // Required but the independent recheck itself came back unparseable: still withheld.
        #expect(BatchExaminerStage.combinedInvariantStatus(ruleVerdict: "invariant_confirmed",
                                                            violationVerdict: "unclear") == "unverified")
        // Not required at all: unchanged from before this fix.
        #expect(BatchExaminerStage.combinedInvariantStatus(ruleVerdict: "invariant_not_required",
                                                            violationVerdict: "violation_confirmed") == "rejected")
        #expect(BatchExaminerStage.combinedInvariantStatus(ruleVerdict: "unclear", violationVerdict: "unclear") == "unclear")
    }

    /// chappy review 2026-12-20 11:26 (b)#2, over-deletion countermeasure, frozen as a regression.
    /// Live, s-171 run2: `examiner_singleWordLineIsPaddedToWidth` (written "a    ") was NOT
    /// failing against the reference implementation, yet both of reverifyExpectations' independent
    /// derivations agreed on the same wrong value ("a bb") and dropped it anyway -- a correlated
    /// error, not independent verification. The fix restricts which literals are even offered to
    /// the drop decision to those whose expression is CURRENTLY FAILING in the real exam output
    /// (reverifyExpectations' own filter, exercised here at the pure-function level it is built
    /// from): a literal from a passing test must never reach the derivation/drop logic at all,
    /// so a correlated-error pair of derivations can no longer discard it for free.
    @Test func onlyLiteralsFromCurrentlyFailingTestsAreOfferedToReverification() {
        let tests = """
        @Test func examiner_singleWordLineIsPaddedToWidth() throws {
            let observed = try (justify(["a"], width: 5).first!)
            #expect(observed == "a    ")
        }
        @Test func examiner_otherCaseIsWrong() throws {
            let observed = try (justify(["x"], width: 3).first!)
            #expect(observed == "xx ")
        }
        """
        // Only examiner_otherCaseIsWrong appears as a recorded issue: the reference
        // implementation agrees with "a    " for the other test, so it never failed.
        let output = """
        ◇ Test examiner_singleWordLineIsPaddedToWidth() started.
        ✔ Test examiner_singleWordLineIsPaddedToWidth() passed.
        ✘ Test examiner_otherCaseIsWrong() recorded an issue at ExaminerScenarioTests.swift:7:5: Expectation failed: observed == "xx "
        ↳ observed == "xx " → false
        ↳   observed → "x  "
        """
        let offered = BatchExaminerStage.expectationLiterals(in: tests).flatMap { name, literals in
            let failingExpressions = Set(BatchExaminerStage.expectationFailures(of: name, in: output)
                .map { BatchExaminerStage.normalized($0.expression) })
            return literals.filter { failingExpressions.contains(BatchExaminerStage.normalized($0.expression)) }
                .map { (name, $0.written) }
        }
        #expect(offered.map(\.0) == ["examiner_otherCaseIsWrong"])
        #expect(offered.map(\.1) == [#""xx ""#])
    }
}

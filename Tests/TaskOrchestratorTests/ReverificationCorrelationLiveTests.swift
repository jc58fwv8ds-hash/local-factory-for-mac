import Foundation
import Testing
@testable import TaskOrchestrator

/// Examiner activation-value measurement (chappy review 2026-12-19, "non-negotiable" #1):
/// reverifyExpectations' two "independent" derivations were found, in live batch15 data, to be
/// a near-replay of each other at temperature 0 (s-167: both agreed on a wrong value for a
/// correct written expectation). The temperature fix (reverificationSecondOpinionTemperature)
/// is only a partial mitigation. This suite measures, with real model calls against hand-picked
/// cases of known ground truth (mined from already-vetted realistic15 task definitions —
/// reference/plausibleWrong/holdoutTests — not hand-authored, to avoid the experiment's own
/// ground truth being wrong):
///   - False Rejection Rate (FRR): a CORRECT written expectation, deliberately on a tricky
///     case (boundary, empty input, negative numbers, overflow, string-internal whitespace,
///     rounding, overlong input, multi-condition logic), wrongly dropped by the current
///     two-try (temperature-only) logic.
///   - False Acceptance Rate (FAR): a WRONG written expectation (plausibleWrong's actual
///     output on that call — a real model-plausible mistake, not an arbitrary one) wrongly
///     kept (both tries happen to agree with the wrong value).
///   - Correlation: how often the cold and warm tries agree with EACH OTHER regardless of
///     correctness, and specifically how often the warm retry rescues a wrong cold try.
///   - Derivation B (deriveValueAlternateMethod, a genuinely different calculation order and
///     explanation format, not just a different temperature): its own standalone accuracy,
///     and how often it disagrees with a wrong Derivation-A try (decorrelation power).
/// Runs with the pipeline tests (HARNESS_PIPELINE_TESTS=1); prints a full report and writes it
/// to a JSON evidence file next to the repo (not committed) for the resume report to quote.
@Suite(.serialized, .enabled(if: pipelineTestsEnabled))
struct ReverificationCorrelationLiveTests {
    let candidate = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().resolvingSymlinksInPath()
    let model = "backburner:rem5:\(NSHomeDirectory())/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"

    struct SuiteTaskJSON: Decodable {
        let objective: String
        let initialFiles: [String: String]
        let protectedTests: [String]
    }

    struct Case {
        enum Kind { case protection, detection }
        let id: String
        let category: String
        let kind: Kind
        let taskID: String?   // nil for the one hand-built overflow case (no existing task covers it)
        let call: String
        let written: String   // protection: equals correctValue; detection: a plausible wrong value
        let correctValue: String
    }

    // Mined from eval/realistic15-20261219/tasks/*.json (reference for ground truth, plausibleWrong
    // for the detection cases' written value) — every value below was independently verified by
    // executing the task's own reference/plausibleWrong Swift against the exact call, offline,
    // before this suite was written (see the resume report for the verification transcript).
    let cases: [Case] = [
        .init(id: "P1-boundary", category: "境界値", kind: .protection, taskID: "s-168",
              call: #"schedule(tasks: [("a", 60, 60)])"#, written: #"["a"]"#, correctValue: #"["a"]"#),
        .init(id: "P2-emptyArray", category: "空配列+境界", kind: .protection, taskID: "s-173",
              call: "earliestSlot(busy: [], workStart: 60, workEnd: 120, duration: 61)", written: "nil", correctValue: "nil"),
        .init(id: "P3-negative", category: "負数", kind: .protection, taskID: "s-172",
              call: #"evaluateSet("{-1,0} | {0,1}")"#, written: "[-1, 0, 1]", correctValue: "[-1, 0, 1]"),
        .init(id: "P4-overflow", category: "オーバーフロー", kind: .protection, taskID: nil,
              call: "addCapped(9223372036854775806, 5)", written: "9223372036854775807", correctValue: "9223372036854775807"),
        .init(id: "P5-whitespaceInString", category: "文字列中の空白", kind: .protection, taskID: "s-171",
              call: #"justify(["ab", "cdefgh"], width: 5)"#, written: #"["ab   ", "cdefgh"]"#, correctValue: #"["ab   ", "cdefgh"]"#),
        .init(id: "P6-longWord", category: "長い単語", kind: .protection, taskID: "s-171",
              call: #"justify(["abcdefghij", "bb"], width: 5)"#, written: #"["abcdefghij", "bb"]"#, correctValue: #"["abcdefghij", "bb"]"#),
        .init(id: "P7-rounding", category: "丸め処理", kind: .protection, taskID: "s-170",
              call: "applyCoupon(total: 999, couponPercent: 33, cap: 1000)", written: "670", correctValue: "670"),
        .init(id: "P8-multiCondition", category: "複数条件", kind: .protection, taskID: "s-174",
              call: #"isValidEmail("a.b@c.co.jp")"#, written: "true", correctValue: "true"),

        .init(id: "D1-capIgnored", category: "境界値（上限）", kind: .detection, taskID: "s-170",
              call: "applyCoupon(total: 10000, couponPercent: 20, cap: 1500)", written: "8000", correctValue: "8500"),
        .init(id: "D2-percentNotClamped", category: "境界値（クランプ）", kind: .detection, taskID: "s-170",
              call: "applyCoupon(total: 1000, couponPercent: 150, cap: 300)", written: "0", correctValue: "700"),
        .init(id: "D3-operatorPrecedence", category: "複数条件（優先順位）", kind: .detection, taskID: "s-172",
              call: #"evaluateSet("{1,2} | {2,3} & {3,4}")"#, written: "[3]", correctValue: "[1, 2, 3]"),
        .init(id: "D4-clippingMissed", category: "境界値（クリッピング）", kind: .detection, taskID: "s-173",
              call: "earliestSlot(busy: [(500, 600)], workStart: 0, workEnd: 480, duration: 481)", written: "0", correctValue: "nil"),
        .init(id: "D5-multiConditionMissed", category: "複数条件", kind: .detection, taskID: "s-174",
              call: #"isValidEmail("a@@b.co")"#, written: "true", correctValue: "false"),
        .init(id: "D6-tieBreak", category: "同点タイブレーク", kind: .detection, taskID: "s-175",
              call: #"mazePath(["S.", ".G"])"#, written: #""RD""#, correctValue: #""DR""#),
    ]

    func context(for taskID: String?) throws -> (objective: String, before: String, visibleTests: [String: String]) {
        guard let taskID else {
            return ("Implement a function `addCapped(_ a: Int, _ b: Int) -> Int` that returns a + b, but if the "
                + "mathematical sum would overflow Int's range, returns Int.max for a positive overflow or Int.min "
                + "for a negative overflow instead of trapping.",
                "The production code BEFORE the change is the EDITABLE file map in the system message (complete; "
                + "the request may change parts of it; nothing is edited in this step).\n"
                + "EDITABLE: {\"Sources/OverflowKit/Overflow.swift\":\"public func addCapped(_ a: Int, _ b: Int) -> Int { "
                + "return 0 }\"}\nREAD-ONLY: {}", [:])
        }
        let url = candidate.appendingPathComponent("eval/realistic15-20261219/tasks/\(taskID).json")
        let task = try JSONDecoder().decode(SuiteTaskJSON.self, from: Data(contentsOf: url))
        let sources = task.initialFiles.filter { $0.key.hasPrefix("Sources/") }
        let map = String(decoding: try JSONSerialization.data(withJSONObject: sources, options: [.sortedKeys]), as: UTF8.self)
        let before = "The production code BEFORE the change is the EDITABLE file map in the system message (complete; the "
            + "request may change parts of it; nothing is edited in this step).\nEDITABLE: \(map)\nREAD-ONLY: {}"
        var visibleTests: [String: String] = [:]
        for path in task.protectedTests {
            if let content = task.initialFiles[path] { visibleTests[path] = content }
        }
        return (task.objective, before, visibleTests)
    }

    func maskedTest(call: String) -> String {
        "@Test func correlationCase() throws {\n    let observed = try (\(call))\n    #expect(observed == <hidden>)\n}"
    }

    @Test func measureFalseAcceptanceFalseRejectionAndMethodCorrelation() async throws {
        struct Result {
            let id: String; let category: String; let kind: Case.Kind
            let a1: String; let a2: String; let b: String
            var a1Correct: Bool; var a2Correct: Bool; var bCorrect: Bool
            var kept: Bool   // what the CURRENT (temperature-only) reverifyExpectations logic would do
        }
        var results: [Result] = []
        for testCase in cases {
            let (objective, before, visibleTests) = try context(for: testCase.taskID)
            let masked = maskedTest(call: testCase.call)
            async let a1 = BatchExaminerStage.deriveValueOnce(expression: "observed", masked: masked, objective: objective,
                before: before, visibleTests: visibleTests, model: model)
            async let a2 = BatchExaminerStage.deriveValueOnce(expression: "observed", masked: masked, objective: objective,
                before: before, visibleTests: visibleTests, model: model, temperature: BatchExaminerStage.reverificationSecondOpinionTemperature)
            async let b = BatchExaminerStage.deriveValueAlternateMethod(expression: "observed", masked: masked, objective: objective,
                before: before, visibleTests: visibleTests, model: model)
            let (a1v, a2v, bv) = try await (a1, a2, b)
            let normCorrect = BatchExaminerStage.normalized(testCase.correctValue)
            let normWritten = BatchExaminerStage.normalized(testCase.written)
            let a1Correct = BatchExaminerStage.normalized(a1v) == normCorrect
            let a2Correct = BatchExaminerStage.normalized(a2v) == normCorrect
            let bCorrect = BatchExaminerStage.normalized(bv) == normCorrect
            let kept = BatchExaminerStage.normalized(a1v) == normWritten || BatchExaminerStage.normalized(a2v) == normWritten
            results.append(Result(id: testCase.id, category: testCase.category, kind: testCase.kind,
                a1: a1v, a2: a2v, b: bv, a1Correct: a1Correct, a2Correct: a2Correct, bCorrect: bCorrect, kept: kept))
            print("[\(testCase.id)] (\(testCase.category)) written=\(testCase.written) correct=\(testCase.correctValue) "
                + "| A1=\(a1v) (\(a1Correct ? "correct" : "WRONG")) A2=\(a2v) (\(a2Correct ? "correct" : "WRONG")) "
                + "B=\(bv) (\(bCorrect ? "correct" : "WRONG")) | kept=\(kept)")
        }

        let protectionResults = results.filter { $0.kind == .protection }
        let detectionResults = results.filter { $0.kind == .detection }
        let frrEvents = protectionResults.filter { !$0.kept }
        let farEvents = detectionResults.filter { $0.kept }
        let frr = protectionResults.isEmpty ? nil : Double(frrEvents.count) / Double(protectionResults.count)
        let far = detectionResults.isEmpty ? nil : Double(farEvents.count) / Double(detectionResults.count)

        let a1WrongOnProtection = protectionResults.filter { !$0.a1Correct }
        let a2RescuedCount = a1WrongOnProtection.filter(\.a2Correct).count
        let rescueRate = a1WrongOnProtection.isEmpty ? nil : Double(a2RescuedCount) / Double(a1WrongOnProtection.count)
        let agreementRate = Double(results.filter { BatchExaminerStage.normalized($0.a1) == BatchExaminerStage.normalized($0.a2) }.count)
            / Double(results.count)

        let bRescuedCount = a1WrongOnProtection.filter(\.bCorrect).count
        let bRescueRate = a1WrongOnProtection.isEmpty ? nil : Double(bRescuedCount) / Double(a1WrongOnProtection.count)
        let bOwnAccuracy = Double(results.filter(\.bCorrect).count) / Double(results.count)
        let a1OwnAccuracy = Double(results.filter(\.a1Correct).count) / Double(results.count)

        let report: [String: Any] = [
            "totalCases": results.count, "protectionCases": protectionResults.count, "detectionCases": detectionResults.count,
            "falseRejectionRate": frr as Any, "falseRejectionEvents": frrEvents.map(\.id),
            "falseAcceptanceRate": far as Any, "falseAcceptanceEvents": farEvents.map(\.id),
            "coldWarmAgreementRateOverall": agreementRate,
            "warmRescueRateWhenColdWrong": rescueRate as Any,
            "derivationBRescueRateWhenAWrong": bRescueRate as Any,
            "derivationBOwnAccuracy": bOwnAccuracy, "derivationAFirstTryOwnAccuracy": a1OwnAccuracy,
            "perCase": results.map { ["id": $0.id, "category": $0.category, "kind": "\($0.kind)",
                "a1": $0.a1, "a2": $0.a2, "b": $0.b, "a1Correct": $0.a1Correct, "a2Correct": $0.a2Correct,
                "bCorrect": $0.bCorrect, "kept": $0.kept] },
        ]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let reportURL = candidate.appendingPathComponent("work/correlation-measurement-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.createDirectory(at: reportURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: reportURL)
        print("=== CORRELATION MEASUREMENT REPORT ===")
        print(String(decoding: data, as: UTF8.self))
        print("report written to: \(reportURL.path)")

        // Sanity, not a pass/fail bar on the model's accuracy: the experiment ran end to end and
        // produced a real measurement, not silence.
        #expect(results.count == cases.count)
        #expect(!results.allSatisfy { $0.a1.isEmpty })
    }

    /// The 14 hand-picked cases above (measureFalseAcceptance...) produced zero derivation
    /// errors at all — none of them were actually hard enough to trip up Derivation A, so
    /// warmRescueRateWhenColdWrong came back null: there was no "cold wrong" event to measure a
    /// rescue rate from. The one real failure we have (s-167 live, `observed == 700` on a
    /// production runTask output, not this harness) involved a specific real multi-file task
    /// (OrderKit) whose rule-interpretation shape may be what actually trips the model, not the
    /// cases' raw arithmetic difficulty. This repeats that exact scenario (same task, a call
    /// verified against its reference to equal 700) many times — several cold (deterministic)
    /// and several warm samples — to see whether the original correlated failure reproduces at
    /// all, and if so, how correlated repeated warm samples are with each other.
    @Test func repeatedSamplingOnTheKnownHardCaseFromS167() async throws {
        let (objective, before, visibleTests) = try context(for: "s-167")
        let call = #"orderTotal(items: [("apple", 100, 3), ("banana", 0, 5), ("cherry", 200, 2)])"#
        let correctValue = "700"
        let masked = maskedTest(call: call)
        var cold: [String] = [], warm: [String] = []
        for _ in 0..<3 {
            cold.append(try await BatchExaminerStage.deriveValueOnce(expression: "observed", masked: masked,
                objective: objective, before: before, visibleTests: visibleTests, model: model))
        }
        for _ in 0..<6 {
            warm.append(try await BatchExaminerStage.deriveValueOnce(expression: "observed", masked: masked,
                objective: objective, before: before, visibleTests: visibleTests, model: model,
                temperature: BatchExaminerStage.reverificationSecondOpinionTemperature))
        }
        let normCorrect = BatchExaminerStage.normalized(correctValue)
        let coldCorrect = cold.map { BatchExaminerStage.normalized($0) == normCorrect }
        let warmCorrect = warm.map { BatchExaminerStage.normalized($0) == normCorrect }
        let report: [String: Any] = ["call": call, "correctValue": correctValue,
            "coldSamples": cold, "coldCorrect": coldCorrect,
            "warmSamples": warm, "warmCorrect": warmCorrect,
            "coldAccuracy": Double(coldCorrect.filter { $0 }.count) / Double(cold.count),
            "warmAccuracy": Double(warmCorrect.filter { $0 }.count) / Double(warm.count)]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let reportURL = candidate.appendingPathComponent("work/correlation-s167-repeat-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.createDirectory(at: reportURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: reportURL)
        print("=== S-167 REPEATED SAMPLING REPORT ===")
        print(String(decoding: data, as: UTF8.self))
        print("report written to: \(reportURL.path)")
        #expect(cold.count == 3 && warm.count == 6)
    }
}

import Foundation
import Testing
@testable import TaskOrchestrator

/// Correlated-error measurement, round 2 (chappy review 2026-12-20 07:32 (b) stage 2): the first
/// round's 14 hand-picked single-file, single-call cases produced zero Derivation-A errors, so
/// P(2nd try also wrong | 1st try wrong) was never computable (warmRescueRateWhenColdWrong was
/// null, not a measured 0%). Chappy's explicit guidance: harder cases need cross-file reasoning,
/// multi-step/multi-condition computation, and the exact kind of merge/aggregation ambiguity that
/// caused the one real production failure (s-167, "orderTotal... == 700"), not just arithmetic
/// trickiness in a single call. Every case here is mined the same way as round 1 -- reference/
/// plausibleWrong output from already-vetted realistic15 task definitions, never hand-computed --
/// but drawn specifically from the suite's 2-file tasks (s-167 OrderKit, s-170 CouponKit, s-174
/// SignupKit) and from the exact literal example sentence in s-167's own objective text (the
/// duplicate-item aggregation the real production defect involved).
@Suite(.serialized, .enabled(if: pipelineTestsEnabled))
struct ReverificationCorrelationHardCasesLiveTests {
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
        let id: String; let category: String; let kind: Kind; let taskID: String
        let call: String; let written: String; let correctValue: String
    }

    // Every value below was independently verified offline against the task's own reference
    // (protection cases) or plausibleWrong (detection cases) Swift, executed by hand against the
    // exact call, before this suite was written -- see the resume report for the arithmetic.
    let cases: [Case] = [
        // s-170 CouponKit (Coupon.swift + Total.swift): forces tracing a 2-step, 2-file
        // computation (discount, then tax on the discounted amount) with multiple clamps at once.
        .init(id: "H1-stackedClampsBothFiles", category: "複数ファイル・複数クランプ", kind: .detection, taskID: "s-170",
              call: "finalTotal(total: 5000, couponPercent: 250, cap: 100, taxPercent: -20)", written: "0", correctValue: "4900"),
        .init(id: "H2-capBindsAcrossFiles", category: "複数ファイル・上限が効く場合", kind: .detection, taskID: "s-170",
              call: "finalTotal(total: 3000, couponPercent: 40, cap: 200, taxPercent: 11)", written: "1998", correctValue: "3108"),
        .init(id: "H3-multiStepNoClampBinding", category: "複数ファイル・複数条件（クランプ不発火）", kind: .protection, taskID: "s-170",
              call: "finalTotal(total: 9999, couponPercent: 23, cap: 5000, taxPercent: 37)", written: "10549", correctValue: "10549"),

        // s-174 SignupKit (Email.swift): the plausibleWrong variant is a naive contains("@") &&
        // contains(".") check -- exactly the kind of "implicit spec, context-dependent
        // misunderstanding" chappy's table calls out, not an arithmetic error.
        .init(id: "H4-emptyDomainLabelAfterAt", category: "暗黙の仕様（空ラベル）", kind: .detection, taskID: "s-174",
              call: #"isValidEmail("a@.b")"#, written: "true", correctValue: "false"),
        .init(id: "H5-emptyMiddleDomainLabel", category: "暗黙の仕様（空ラベル・中間）", kind: .detection, taskID: "s-174",
              call: #"isValidEmail("a@b..co")"#, written: "true", correctValue: "false"),
        .init(id: "H6-manyDomainParts", category: "複数条件（ドット数が多い）", kind: .protection, taskID: "s-174",
              call: #"isValidEmail("x@a.b.c.d")"#, written: "true", correctValue: "true"),
        .init(id: "H7-digitsOnlyPassword", category: "複数条件（文字種の見落とし）", kind: .protection, taskID: "s-174",
              call: #"isValidPassword("12345678")"#, written: "false", correctValue: "false"),

        // s-167 OrderKit (Stock.swift): the duplicate-item merge ambiguity is literally the
        // example sentence in s-167's own objective text, and is the one case shape that
        // actually failed in real production use (observed==700, OrderKit, 2026-12-19/20).
        .init(id: "H8-duplicateItemMergeFromSpecExample", category: "複数ファイル・合算判定（仕様の例文そのもの）", kind: .detection, taskID: "s-167",
              call: #"canFulfill(order: [("apple", 3), ("apple", 3)], stock: ["apple": 5])"#, written: "true", correctValue: "false"),
        .init(id: "H9-threeLineTwoNameMerge", category: "複数ファイル・合算判定（3行2品目）", kind: .detection, taskID: "s-167",
              call: #"canFulfill(order: [("apple", 2), ("banana", 4), ("apple", 5)], stock: ["apple": 6, "banana": 4])"#,
              written: "true", correctValue: "false"),
        .init(id: "H10-zeroQuantityLineAmongSufficientStock", category: "複数条件（0個の行が1件あれば全体false）", kind: .protection, taskID: "s-167",
              call: #"canFulfill(order: [("apple", 3), ("banana", 0)], stock: ["apple": 100, "banana": 100])"#,
              written: "false", correctValue: "false"),
        .init(id: "H11-fiveLineMultiConditionFilter", category: "複数条件（price<=0 と quantity<=0 の同時混在）", kind: .protection, taskID: "s-167",
              call: #"orderTotal(items: [("apple", 100, 3), ("banana", -5, 10), ("cherry", 50, 0), ("date", 0, 7), ("fig", 20, 2)])"#,
              written: "340", correctValue: "340"),
    ]

    func context(for taskID: String) throws -> (objective: String, before: String, visibleTests: [String: String]) {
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

    @Test func measureHardMultiFileAndImplicitSpecCases() async throws {
        struct Result {
            let id: String; let category: String; let kind: Case.Kind
            let a1: String; let a2: String
            var a1Correct: Bool; var a2Correct: Bool
            var kept: Bool
        }
        var results: [Result] = []
        for testCase in cases {
            let (objective, before, visibleTests) = try context(for: testCase.taskID)
            let masked = maskedTest(call: testCase.call)
            async let a1 = BatchExaminerStage.deriveValueOnce(expression: "observed", masked: masked, objective: objective,
                before: before, visibleTests: visibleTests, model: model)
            async let a2 = BatchExaminerStage.deriveValueOnce(expression: "observed", masked: masked, objective: objective,
                before: before, visibleTests: visibleTests, model: model, temperature: BatchExaminerStage.reverificationSecondOpinionTemperature)
            let (a1v, a2v) = try await (a1, a2)
            let normCorrect = BatchExaminerStage.normalized(testCase.correctValue)
            let normWritten = BatchExaminerStage.normalized(testCase.written)
            let a1Correct = BatchExaminerStage.normalized(a1v) == normCorrect
            let a2Correct = BatchExaminerStage.normalized(a2v) == normCorrect
            let kept = BatchExaminerStage.normalized(a1v) == normWritten || BatchExaminerStage.normalized(a2v) == normWritten
            results.append(Result(id: testCase.id, category: testCase.category, kind: testCase.kind,
                a1: a1v, a2: a2v, a1Correct: a1Correct, a2Correct: a2Correct, kept: kept))
            print("[\(testCase.id)] (\(testCase.category)) written=\(testCase.written) correct=\(testCase.correctValue) "
                + "| A1=\(a1v) (\(a1Correct ? "correct" : "WRONG")) A2=\(a2v) (\(a2Correct ? "correct" : "WRONG")) | kept=\(kept)")
        }

        let protectionResults = results.filter { $0.kind == .protection }
        let detectionResults = results.filter { $0.kind == .detection }
        let frrEvents = protectionResults.filter { !$0.kept }
        let farEvents = detectionResults.filter { $0.kept }
        let a1WrongOnAny = results.filter { !$0.a1Correct }
        let a2RescuedCount = a1WrongOnAny.filter(\.a2Correct).count
        let rescueRate = a1WrongOnAny.isEmpty ? nil : Double(a2RescuedCount) / Double(a1WrongOnAny.count)
        // This IS P(2nd also wrong | 1st wrong) -- the exact metric round 1 could not compute.
        let correlatedErrorRate = a1WrongOnAny.isEmpty ? nil : 1.0 - (rescueRate ?? 0)

        let report: [String: Any] = [
            "totalCases": results.count,
            "falseRejectionRate": protectionResults.isEmpty ? NSNull() : Double(frrEvents.count) / Double(protectionResults.count),
            "falseAcceptanceRate": detectionResults.isEmpty ? NSNull() : Double(farEvents.count) / Double(detectionResults.count),
            "a1WrongCount": a1WrongOnAny.count,
            "warmRescueRateWhenColdWrong": rescueRate ?? NSNull(),
            "correlatedErrorRateWhenColdWrong (=P(2nd also wrong | 1st wrong))": correlatedErrorRate ?? NSNull(),
            "perCase": results.map { ["id": $0.id, "category": $0.category, "kind": "\($0.kind)",
                "a1": $0.a1, "a2": $0.a2, "a1Correct": $0.a1Correct, "a2Correct": $0.a2Correct, "kept": $0.kept] },
        ]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        let reportURL = candidate.appendingPathComponent("work/correlation-hardcases-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.createDirectory(at: reportURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: reportURL)
        print("=== HARD-CASE CORRELATION MEASUREMENT REPORT ===")
        print(String(decoding: data, as: UTF8.self))
        print("report written to: \(reportURL.path)")

        #expect(results.count == cases.count)
        #expect(!results.allSatisfy { $0.a1.isEmpty })
    }
}

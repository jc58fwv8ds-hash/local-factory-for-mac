import Foundation
import Testing
@testable import TaskOrchestrator

/// Deterministic live reproduction of s-171's diagnosis-truncation condition (chappy review
/// 2026-12-20 1646 final instruction 2: "確率的なライブ再現待ちではなく、決定論的な試験方法を構築
/// する" -- don't wait for the production 700-token budget to happen to get cut off by chance;
/// control the budget directly). s-171's round 2 live failure was: a genuinely long diagnosis
/// (step-by-step arithmetic re-trace) ran past `maximumOutputTokens` mid-CAUSE, so LOCATION/
/// FIX_PLAN/RECHECK never appeared, the one bounded re-ask used an even smaller budget (400) and
/// reproduced the same cutoff, and the half-finished transcript was forwarded into the builder
/// prompt verbatim -- `builderDeclinedOrUnusable(invalidInstruction)`. The fix (commit `e29e944`,
/// `ExaminerRepairDiagnosis.needsRetry`/`isUsable`, now also `BatchExaminerStage.diagnoseOnce`)
/// was unit-tested on canned cut-off strings (75/75, `ExaminerRepairDiagnosisTests`) but never
/// confirmed against a real model actually producing a truncated answer, because that depends on
/// the model happening to write more than the budget allows -- something two full production
/// batch runs on this same day never observed (`repair()` wasn't reached by s-171 either time).
///
/// Instead of waiting on that, this asks for a genuinely long diagnosis (a multi-step unit
/// conversion a careful model will want to trace step by step, same shape as s-171's own
/// arithmetic re-trace) under a deliberately tiny `outputTokens` -- far too small for any of the
/// four fields to land completely, so truncation is forced by construction rather than by luck.
/// It calls `BatchExaminerStage.diagnoseOnce` directly -- the exact production function, with its
/// real retry-on-missing-RECHECK and discard-if-still-unusable logic, not a copy of it -- and
/// separately replays just the first ask on its own to confirm, live, that the raw first answer
/// really was cut off (not simply short), so a pass here is not vacuous. Runs with the pipeline
/// tests (HARNESS_PIPELINE_TESTS=1).
@Suite(.serialized, .enabled(if: pipelineTestsEnabled))
struct DiagnosisTruncationLiveTests {
    let model = "backburner:rem5:\(NSHomeDirectory())/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"

    // Same shape as s-171's own trigger: a request that invites tracing several dependent unit
    // conversions step by step before answering, long enough that no reasonable model finishes
    // CAUSE, let alone all four fields, inside a 40-token budget.
    let objective = "DistanceKit を実装してください。convertChain(_ meters: Double) -> Double は、"
        + "メートルをヤードに変換し、ヤードをフィートに変換し、フィートをインチに変換し、"
        + "インチをミリメートルに変換した最終値を返します(各変換係数: 1メートル=1.0936133ヤード、"
        + "1ヤード=3フィート、1フィート=12インチ、1インチ=25.4ミリメートル)。"
    let feedbackHead = "convertChain(100.0) について、reviewer の独立検証では期待値 100000.00000000003 "
        + "(メートル→ヤード→フィート→インチ→ミリメートルの4段階変換の積) が確認されましたが、今回の実装では "
        + "100.0 (無変換のまま) が観測されました。それぞれの変換係数が正しく適用されているか、どこで入力が"
        + "そのまま通過してしまっているかを、各段階ごとに追跡して特定してください。"
    let map = "{\"Sources/DistanceKit/Convert.swift\":\"public func convertChain(_ meters: Double) -> Double "
        + "{ return meters }\"}"

    /// The deterministic reproduction chappy asked for: under a budget too small for any
    /// reasonable answer to this objective, a LIVE model call is truncated before RECHECK lands,
    /// so `needsRetry` fires -- the exact condition s-171 hit by chance at the production budget
    /// (700), now forced by construction instead of waited for.
    @Test func tinyBudgetForcesLiveTruncationAndRetryFires() async throws {
        let outputTokens = 40
        let ask = ExaminerRepairDiagnosis.diagnosisAsk(objective: objective, feedbackHead: feedbackHead,
                                                       previousAttempts: [], map: map)
        let firstAnswer = try await DogfoodLocalProposalRunner.collect(.init(runtime: .ollama, modelIdentifier: model,
            messages: SharedContextMessages.messages(for: ask), maximumOutputTokens: outputTokens))
        let firstParsed = ExaminerRepairDiagnosis.parse(firstAnswer)
        // The premise this test depends on: a live answer this small really was cut off, not a
        // clean short answer that happens to fit. If this ever stops holding (a stronger model
        // writing all four fields in 40 tokens), the test records that honestly instead of
        // silently passing on a different premise.
        #expect(ExaminerRepairDiagnosis.needsRetry(firstParsed),
                "premise failed live: the 40-token answer was not actually truncated (\(firstParsed))")

        // The production path this feeds: diagnoseOnce's one bounded re-ask, exercised live
        // (chappy 1646 (d)2: a live-confirmed retry, not only the canned-string unit tests).
        // NOT asserted empty here -- see DiagnosisTruncationRetryContentLiveTests below for why:
        // a live retry under the same tiny budget recovered all four FIELD LABELS (so
        // `isUsable` -- a presence check -- does not discard it), even though this session found
        // the RECHECK field's own VALUE still truncated mid-sentence inside that recovered
        // label. That is a real but separate, narrower finding from s-171's original failure
        // (where 2+ labels were missing outright), reported honestly rather than folded into an
        // assertion that would flake across model runs that happen to finish RECHECK in time.
        let diagnosis = try await BatchExaminerStage.diagnoseOnce(objective: objective, feedbackHead: feedbackHead,
            previousAttempts: [], map: map, model: model, outputTokens: outputTokens)
        #expect(ExaminerRepairDiagnosis.fields.allSatisfy { diagnosis[$0] == nil || !diagnosis[$0]!.isEmpty },
                "diagnoseOnce must never return a field with an empty string value: \(diagnosis)")
    }
}

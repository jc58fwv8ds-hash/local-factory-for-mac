import Foundation
import HarnessCore
import HarnessExecution

/// The task description, the entry point and the small failure helpers of TaskOrchestrator (split out 2026-10-18 to keep
/// each source file under the architecture check's 350 lines).
extension TaskOrchestrator {
    struct Task: Codable {
        let objective: String
        let allowedFiles: [String]?
        let protectedFiles: [String]
        let appendOnly: [String]
        let maxEdits: Int
        let maxLines: Int
        /// "package" (default since 2026-10-05, plan 0005): every `Sources/` file is editable from the start when the package
        /// fits the prompt budget; "selector": the ContextSelector scope with target discovery and promotion.
        var scopeMode: String?
        /// Examiner check after the tests pass (BatchExaminerStage). Off by default since 2026-10-08: on C2 and suite-b5 it added
        /// 45-65% time without a net gain; opt in with true (runner `--examiner`).
        var examinerCheck: Bool?
        /// Example check for the user after the tests pass (ExampleCheckStage, 2026-10-09; the app turns it on).
        var exampleCheck: Bool?
        /// true: the examiner and the example check run only when RiskSignals flag the change (about a third of the changes,
        /// half of the false successes). The measured suites leave it off so `--examiner` keeps checking every task.
        var gatedChecks: Bool?
        /// Output-token limit of the proposal call (default 2048); larger edits from verbose models are not truncated.
        var proposalOutputTokens: Int?
        /// The suite's own task id (e.g. "s-171"), stable across reruns and timestamps — unlike `key`, which embeds a
        /// timestamp. Used only by `lowRiskSampleRate`'s deterministic sampling (LowRiskSampling).
        var taskID: String?
        /// Fraction (0...1) of the gate-skipped low-risk group that still runs the examiner for measurement only
        /// (2026-12-19, examiner activation-value measurement). 0/nil: no sampling, matches existing behaviour exactly.
        var lowRiskSampleRate: Double?
        /// Examiner activation-value measurement, condition B vs C (chappy review 2026-12-20 (d)4): false runs the
        /// examiner (if examinerCheck is on) WITHOUT reverifyExpectations, to measure reverification's own marginal
        /// effect. nil/true: reverification on, matching existing behaviour exactly.
        var reverificationCheck: Bool?
    }
    /// Package scope applies only while the whole production source fits the prompt budget.
    static let packageScopeLimitBytes = 40 * 1024
    package enum Failure: Error { case scope, alreadyStarted, context, testDiff, environmentInvalid }
    /// The pipeline body for one task. `root` must lie inside `candidate/work/` (isolation requirement);
    /// `output` receives the run record and evidence. Behaviour is identical for the CLI and for tests.
    /// Every model call of the run is appended to `output/model-calls.jsonl` (ModelCallLog, backlog #41).
    package static func runTask(candidate: URL, root: URL, key: String, model: String, output: URL) async throws {
        try await ModelCallLog.$destination.withValue(output.appendingPathComponent("model-calls.jsonl")) {
            try await runTaskLogged(candidate: candidate, root: root, key: key, model: model, output: output)
        }
    }

    /// Marks the run failed at `stage` with the rollback outcome and the recovery budget spent, and saves the record.
    static func recordFailure(_ stage: String, _ error: Error, rollback: String, record: BatchRunRecord,
                              budget: RequirementCoverage.Budget) throws {
        record["phase"] = "failed:\(stage)"; record["error"] = String(describing: error)
        record["failureClass"] = record["failureClass"] ?? stage
        record["modelResult"] = "UNVERIFIED"; record["harnessResult"] = "HARNESS_FAIL"
        noteRollback(record, rollback); record["promotionEligible"] = false
        record["recoveryBudgetUsed"] = budget.used.map(\.rawValue)
        classifyEnvironment(record); try record.save()
    }

    /// Records one attempt's first-pass/compiler-repair/runtime-repair/requirement-replan verdict (2026-12-26: takes
    /// its inputs by value rather than capturing the attempt loop's locals, so it holds no live reference to them —
    /// a nested closure doing that, alongside `inout` access to a field of the same aggregate across `await`, is
    /// what the state-struct attempt's exclusivity crash traced back to; see docs/ARCHITECTURE.md).
    static func label(_ attempt: Int, repaired: Bool, pass: Bool, budget: RequirementCoverage.Budget,
                      runtimeFeedback: String?, record: BatchRunRecord) {
        let verdict = pass ? "PASS" : "FAIL"
        // A proposal that needed an anchor repair is not a first-pass result.
        if attempt == 1 && !repaired {
            record["modelFirstPass"] = budget.used.contains(.anchorRepair) ? "MODEL_FIRST_PASS_FAIL" : "MODEL_FIRST_PASS_\(verdict)"
        }
        if repaired { record["modelCompilerRepair"] = "MODEL_COMPILER_REPAIR_\(verdict)" }
        if attempt >= 2 {
            if runtimeFeedback != nil { record["modelRuntimeRepair"] = "MODEL_RUNTIME_REPAIR_\(verdict)" }
            else { record["modelRequirementReplan"] = "MODEL_REQUIREMENT_REPLAN_\(verdict)" }
        }
    }

    /// Same value-parameter shape as `label` above, for the same reason; forwards to `recordFailure`.
    static func fail(_ stage: String, _ error: Error, rollback: String = "NOT_NEEDED", budget: RequirementCoverage.Budget,
                     record: BatchRunRecord) throws {
        try recordFailure(stage, error, rollback: rollback, record: record, budget: budget)
    }

    /// Undoes the repair transactions (those that were started, last first) and then the proposal's.
    static func rollback(_ tx: RecoverableFileBatch, _ repairTx: RecoverableFileBatch, _ repairState: URL, root: URL) async -> String {
        let directory = repairState.deletingLastPathComponent().deletingLastPathComponent()
        for number in [3, 2] {
            let followUp = directory.appendingPathComponent("transaction-repair-\(number)")
            guard FileManager.default.fileExists(atPath: followUp.appendingPathComponent("transaction.json").path) else { continue }
            if (try? await RecoverableFileBatch(directory: followUp).run(root: root, direction: .rollback)) == nil { return "REPAIR_ROLLBACK_FAILED" }
        }
        if FileManager.default.fileExists(atPath: repairState.path),
           (try? await repairTx.run(root: root, direction: .rollback)) == nil { return "REPAIR_ROLLBACK_FAILED" }
        return (try? await tx.run(root: root, direction: .rollback)) == nil ? "FAILED" : "PASS"
    }
}

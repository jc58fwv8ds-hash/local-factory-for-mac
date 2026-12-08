import Foundation
import HarnessCore

/// The model the production/evaluation checks run against: `HARNESS_PRODUCTION_E2E`, `HARNESS_SINGLE_ITEM_E2E`,
/// `HARNESS_REPLAN_EVAL`, `HARNESS_REPLAN_LONG_EVAL`, `HARNESS_REPLY_SUGGESTIONS_EVAL` and `HARNESS_CONVERSATION_EVAL`.
/// Default is rem5/Qwen4 (2026-12-06), the current main model; these checks call `LocalInferenceService` directly, so
/// the rem5 server (`~/rem5-serve/serve.sh`, 127.0.0.1:8088) must already be running before they do.
/// Set `HARNESS_EVAL_MODEL=qwen3.8-27b-ollama` to measure against the older Ollama-era engine instead (e.g. to compare
/// against the README's pre-rem5 reference numbers).
enum EvaluationModelTarget {
    static func resolved() throws -> ModelSelection {
        switch ProcessInfo.processInfo.environment["HARNESS_EVAL_MODEL"] ?? "rem5" {
        case "rem5":
            let entry = ModelCatalogEntry.rem5Qwen4
            return ModelSelection(
                identifier: try require(entry.identifier(for: .backburner)),
                displayName: entry.displayName,
                runtime: .backburner,
                capabilities: entry.capabilities
            )
        case "qwen3.8-27b-ollama":
            let entry = try require(ModelCatalogEntry.recommended.first { $0.id == "qwen-3.8-27b-q4" })
            return ModelSelection(
                identifier: try require(entry.identifier(for: .ollama)),
                displayName: entry.displayName,
                runtime: .ollama
            )
        case let other:
            throw CheckFailure(
                description: "Unknown HARNESS_EVAL_MODEL '\(other)' (use 'rem5' or 'qwen3.8-27b-ollama')"
            )
        }
    }
}

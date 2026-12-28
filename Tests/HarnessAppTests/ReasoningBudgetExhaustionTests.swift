import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// 2026-12-28 (実制作1件目、`~/factory-task1-fix.md`続きの監督指示): task 1's GUI retry stalled
/// repeatedly with `emptyResponse`-shaped failures against the real ShokubutsuMizuyariKanriSuru4
/// project. Confirmed live against the actual running rem5 server (curl, 80-token budget, same
/// `chat_template_kwargs: {"reasoning_effort": "low"}` Harness always sends) that Qwen4's reasoning
/// template streams its whole chain-of-thought on the separate `reasoning_content` delta field while
/// `content` stays nil -- a complex/large prompt can exhaust the entire `maximumOutputTokens` budget
/// on reasoning alone (`finish_reason:"length"`), indistinguishable to a `content`-only reader from a
/// genuinely broken/empty reply. These tests pin the fix: detecting that specific condition and
/// retrying once with thinking fully disabled.
struct ReasoningBudgetExhaustionTests {
    /// A real captured SSE line from a diagnostic call to the live rem5 server (2026-12-28,
    /// `chat_template_kwargs: {"reasoning_effort": "low"}`, max_tokens 80): reasoning streamed, content nil.
    static let realReasoningLine = #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"reasoning_content":"The"}}],"created":1798448862,"id":"chatcmpl-x","model":"qwen4-rem5","object":"chat.completion.chunk"}"#
    static let realContentLine = #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"content":"Here"}}],"created":1798448862,"id":"chatcmpl-x","model":"qwen4-rem5","object":"chat.completion.chunk"}"#
    static let realRoleOnlyLine = #"data: {"choices":[{"finish_reason":null,"index":0,"delta":{"role":"assistant","content":null}}],"created":1798448862,"id":"chatcmpl-x","model":"qwen4-rem5","object":"chat.completion.chunk"}"#
    static let realFinishLine = #"data: {"choices":[{"finish_reason":"length","index":0,"delta":{}}],"created":1798448874,"id":"chatcmpl-y","model":"qwen4-rem5","object":"chat.completion.chunk"}"#

    @Test func parserDistinguishesReasoningOnlyLinesFromContentLinesAndFromNeither() throws {
        #expect(InferenceStreamParser.openAICarriesReasoning(Self.realReasoningLine))
        #expect(try InferenceStreamParser.openAIContent(from: Self.realReasoningLine) == nil)

        #expect(!InferenceStreamParser.openAICarriesReasoning(Self.realContentLine))
        #expect(try InferenceStreamParser.openAIContent(from: Self.realContentLine) == "Here")

        #expect(!InferenceStreamParser.openAICarriesReasoning(Self.realRoleOnlyLine))
        #expect(try InferenceStreamParser.openAIContent(from: Self.realRoleOnlyLine) == nil)

        // A `[DONE]`/terminal line with an empty delta (e.g. finish_reason:"length") carries neither.
        #expect(!InferenceStreamParser.openAICarriesReasoning(Self.realFinishLine))
        #expect(try InferenceStreamParser.openAIContent(from: Self.realFinishLine) == nil)
    }

    @Test func payloadEncoderSendsReasoningEffortByDefaultAndEnableThinkingFalseOnlyWhenAsked() throws {
        let request = InferenceRequest(runtime: .backburner, modelIdentifier: "rem5:test.gguf",
                                       messages: [.init(role: .user, content: "hi")], maximumOutputTokens: 256)

        let defaultBody = try JSONSerialization.jsonObject(with: InferencePayloadEncoder.body(for: request)) as? [String: Any]
        let defaultKwargs = try #require(defaultBody?["chat_template_kwargs"] as? [String: Any])
        #expect(defaultKwargs["reasoning_effort"] as? String == "low")
        #expect(defaultKwargs["enable_thinking"] == nil, "must never send both at once -- confirmed live 2026-12-27 this is a hard Jinja error")

        let retryBody = try JSONSerialization.jsonObject(
            with: InferencePayloadEncoder.body(for: request, disableThinking: true)) as? [String: Any]
        let retryKwargs = try #require(retryBody?["chat_template_kwargs"] as? [String: Any])
        #expect(retryKwargs["enable_thinking"] as? Bool == false)
        #expect(retryKwargs["reasoning_effort"] == nil, "must never send both at once -- confirmed live 2026-12-27 this is a hard Jinja error")
    }

    /// Opt-in live test (same convention as Rem5ChatReuseLiveTests etc.): HARNESS_REM5_LIVE_CHAT=1.
    /// Reproduces the exact reasoning-exhaustion scenario against the real running server (a tight
    /// 80-token budget on a prompt that invites step-by-step reasoning) and confirms
    /// `LocalInferenceService.events(for:)` -- the public, retry-wrapped entry point every caller
    /// (chat, the orchestrated code-edit run, the CLI) uses -- recovers automatically instead of
    /// throwing, by actually receiving real answer text back.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_CHAT"] == "1"))
    func aTightBudgetThatWouldExhaustOnReasoningAloneStillProducesAnAnswer() async throws {
        let model = "rem5:{home}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
        try await Rem5Server.shared.ensureRunning(model: try #require(Rem5Server.modelPath(from: model)))
        let request = InferenceRequest(
            runtime: .backburner, modelIdentifier: model,
            messages: [
                .init(role: .system, content: "You are a careful Swift code editor. Think step by step before answering."),
                .init(role: .user, content: #"Fix this Swift test file so it compiles: func foo() { let x: Int = "bad" }"#)
            ],
            maximumOutputTokens: 80, temperature: 0.2)
        var collected = ""
        for try await piece in await LocalInferenceService().events(for: request) { collected += piece }
        #expect(!collected.isEmpty, "the one-time thinking-disabled retry must still produce real answer text")
    }
}

import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// 項目7(2026-12-10本人決定): プロンプト量の計測・内訳と、文脈上限へ近づいたときの警告。計測はプロンプトの組み立てを
/// 変えない観測専用(≈2 bytes/token の既存の見積もりを再利用: DogfoodLocalProposalRunner.contextWindow と同じ比率)。
@Suite(.serialized)   // PromptBudgetMonitor is process-wide shared state
struct PromptBudgetTests {
    @Test func tokenEstimateUsesTheSameTwoBytesPerTokenRatioAsElsewhereInTheCodebase() {
        #expect(PromptTokenEstimate.tokens(forUTF8Bytes: 2_000) == 1_000)
        #expect(PromptTokenEstimate.tokens(for: String(repeating: "a", count: 200)) == 100)
    }

    @Test func systemMessagesAreTheirOwnCategory() {
        let message = InferenceMessage(role: .system, content: "system preamble")
        #expect(PromptTokenEstimate.category(for: message) == .system)
    }

    @Test func quotedSourceReferencesAreCountedSeparatelyFromOrdinaryHistory() {
        let quoted = InferenceMessage(role: .user, content: "[HARNESS_SOURCE_REFERENCE]\nsome file content\n[END_HARNESS_SOURCE_REFERENCE]")
        #expect(PromptTokenEstimate.category(for: quoted) == .sourceCitation)
        let plain = InferenceMessage(role: .user, content: "こんにちは、お願いします")
        #expect(PromptTokenEstimate.category(for: plain) == .history)
    }

    @Test func toolOutputSignalsAreHeuristicallyCountedApart() {
        let buildOutput = InferenceMessage(role: .user, content: "xcodebuild: ** BUILD FAILED **\nerror: something broke")
        #expect(PromptTokenEstimate.category(for: buildOutput) == .toolResult)
    }

    @Test func breakdownSumsEachCategoryAndTheTotal() {
        let messages = [
            InferenceMessage(role: .system, content: String(repeating: "s", count: 100)),
            InferenceMessage(role: .user, content: "[HARNESS_SOURCE_REFERENCE]\n" + String(repeating: "c", count: 200) + "\n[END_HARNESS_SOURCE_REFERENCE]"),
            InferenceMessage(role: .user, content: String(repeating: "h", count: 300)),
        ]
        let breakdown = PromptTokenEstimate.breakdown(for: messages)
        #expect(breakdown.system == 50)
        #expect(breakdown.sourceCitation == PromptTokenEstimate.tokens(for: messages[1].content))
        #expect(breakdown.history == 150)
        #expect(breakdown.total == breakdown.system + breakdown.sourceCitation + breakdown.toolResult + breakdown.history)
    }

    @Test func monitorStaysQuietBelowTheWarningLineAndFiresOnceAboveIt() {
        let smallBreakdown = PromptTokenEstimate.Breakdown()
        #expect(PromptBudgetMonitor.note(tokens: 100, breakdown: smallBreakdown) == nil)
        let bigBreakdown = PromptTokenEstimate.Breakdown()
        let first = PromptBudgetMonitor.note(tokens: PromptBudgetMonitor.warningThresholdTokens + 1, breakdown: bigBreakdown)
        #expect(first != nil)
        let latest = PromptBudgetMonitor.latest
        #expect(latest?.generation == first?.generation)
        // A second crossing bumps the generation so a caller can tell it is a fresh one worth telling the user again.
        let second = PromptBudgetMonitor.note(tokens: PromptBudgetMonitor.warningThresholdTokens + 2, breakdown: bigBreakdown)
        #expect(second?.generation == (first?.generation ?? 0) + 1)
    }

    @Test func activityEventNamesTheEstimateAndEachCategory() throws {
        var project = HarnessProject.starter
        let breakdown = PromptTokenEstimate.Breakdown()
        let warning = PromptBudgetMonitor.Warning(tokens: 40_000, breakdown: breakdown, at: .now)
        ProjectInferenceWorkflow.promptBudgetWarning(warning, in: &project)
        let event = try #require(project.activity.first)
        #expect(event.kind == .warning)
        #expect(event.detail.contains("40000"))
    }

    /// The real chain the app uses (LoggingInferenceProvider → ModelCallLog.record → PromptBudgetMonitor), not just
    /// the pieces in isolation: a prompt big enough to cross the warning line is both logged with its breakdown and
    /// recorded in the monitor, without truncating or failing the call itself.
    @Test func theAppsLoggingProviderMeasuresAndWarnsWithoutChangingTheCall() async throws {
        struct Echo: ModelInferenceProvider {
            func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
                AsyncThrowingStream { $0.yield("ok"); $0.finish() }
            }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("calls-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("run.jsonl")
        let huge = String(repeating: "大きな文脈。", count: PromptBudgetMonitor.warningThresholdTokens)   // well over the budget
        let request = InferenceRequest(runtime: .ollama, modelIdentifier: "m",
                                       messages: [InferenceMessage(role: .user, content: huge)], maximumOutputTokens: 50)
        var text = ""
        await ModelCallLog.$destination.withValue(file) {
            do {
                for try await piece in await LoggingInferenceProvider(base: Echo()).events(for: request) { text += piece }
            } catch {}
        }
        #expect(text == "ok")   // the call itself is unaffected: nothing is truncated or failed because of the budget
        // LoggingInferenceProvider writes to its own fixed daily file (by design, unaffected by $destination), not `file`.
        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"
        let loggedFile = LoggingInferenceProvider.folder.appendingPathComponent(formatter.string(from: Date()) + ".jsonl")
        let lines = try String(contentsOf: loggedFile, encoding: .utf8).split(separator: "\n")
        let entry = try #require(JSONSerialization.jsonObject(with: Data(lines.last!.utf8)) as? [String: Any])
        #expect((entry["promptTokensEstimate"] as? Int ?? 0) > PromptBudgetMonitor.warningThresholdTokens)
        #expect(entry["promptBudgetWarning"] != nil)
        #expect(((entry["promptTokensByCategory"] as? [String: Int])?["history"] ?? 0) > 0)
    }
}

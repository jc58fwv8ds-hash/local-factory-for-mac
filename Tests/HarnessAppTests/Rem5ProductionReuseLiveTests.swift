import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// A scripted 制作 conversation through the real rem5 server, through the App's own steps (accept the instruction, build
/// the prompt, record the answer). Records, per turn, how many
/// prompt tokens the server took from its cache and how many it read, and checks that what the user said early is still
/// answered. Opt-in: HARNESS_REM5_LIVE_PRODUCTION=1 (same needs as Rem5ServerTests' live test); the rows go to
/// HARNESS_REM5_LIVE_PRODUCTION_OUT when it is set.
struct Rem5ProductionReuseLiveTests {
    static let turns = [
        "家計簿アプリを作りたい。まず画面の構成を考えて。覚えておいてほしいこと：入力する項目は日付・金額・メモの3つだけ。",
        "入力画面はもっと簡単にしたい。キーボードだけで入力できるようにして。",
        "カテゴリは後から選べるようにして。",
        "月ごとの合計を見る画面も欲しい。",
        "グラフは棒グラフがいい。",
        "データは Mac の中だけに保存して。クラウドは使わない。",
        "ここまでの案を短くまとめて。",
        "書き出しは CSV で。",
        "削除は確認を挟んで。",
        "最初に決めた入力項目を、3つとも挙げて。",
        "ダークモードにも対応して。",
        "全体をもう一度、画面ごとに一行でまとめて。"
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_PRODUCTION"] == "1"))
    func aProductionConversationReusesThePromptTheServerAlreadyRead() async throws {
        let model = "rem5:{home}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
        try await Rem5Server.shared.ensureRunning(model: try #require(Rem5Server.modelPath(from: model)))
        let selection = ModelSelection(identifier: model, displayName: "Qwen4", runtime: .backburner)
        var project = HarnessProject(name: "家計簿アプリ", summary: "Mac の家計簿", targets: [.macOS], stage: .design, progress: 0,
                                     currentActivity: "相談中", workItems: [], activity: [], conversation: [])
        var rows: [[String: Any]] = []
        for (index, text) in Self.turns.enumerated() {
            let workItem = ProjectInferenceWorkflow.accept(instruction: text, workItemID: UUID(), in: &project)
            let request = InferenceRequest(runtime: .backburner, modelIdentifier: model,
                                           messages: ProjectPromptBuilder.messages(for: project),
                                           maximumOutputTokens: 700, temperature: 0)
            var body = try #require(try JSONSerialization.jsonObject(with: InferencePayloadEncoder.body(for: request)) as? [String: Any])
            body["stream"] = false
            body.removeValue(forKey: "stream_options")
            var call = URLRequest(url: URL(string: LocalInferenceService.rem5ChatURL)!)
            call.httpMethod = "POST"
            call.setValue("application/json", forHTTPHeaderField: "Content-Type")
            call.httpBody = try JSONSerialization.data(withJSONObject: body)
            call.timeoutInterval = 600
            let started = Date()
            let (data, _) = try await URLSession.shared.data(for: call)
            let reply = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any], "\(String(decoding: data, as: UTF8.self))")
            let raw = (((reply["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String) ?? ""
            // as the App keeps it: without the reference labels the model sometimes repeats at the start
            let answer = ConversationResponseText.visibleText(raw)
            let timings = reply["timings"] as? [String: Any] ?? [:]
            let cached = timings["cache_n"] as? Int ?? -1
            let read = timings["prompt_n"] as? Int ?? -1
            rows.append(["turn": index, "cached": cached, "read": read, "prompt_ms": timings["prompt_ms"] as? Double ?? -1,
                         "seconds": Date().timeIntervalSince(started), "answer": String(answer.prefix(300))])
            print("CHAT turn \(index): cached \(cached) read \(read) \(String(answer.prefix(60)).replacingOccurrences(of: "\n", with: " "))")
            ProjectInferenceWorkflow.complete(response: answer, model: selection, workItemID: workItem, in: &project)
        }
        if let out = ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_PRODUCTION_OUT"] {
            try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted]).write(to: URL(fileURLWithPath: out))
        }
        await ModelRuntimes.shared.shutdown()
        let recall = try #require(rows[9]["answer"] as? String)
        #expect(recall.contains("日付") && recall.contains("金額") && recall.contains("メモ"), "\(recall)")
    }
}

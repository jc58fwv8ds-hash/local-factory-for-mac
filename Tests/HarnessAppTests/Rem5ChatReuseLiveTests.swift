import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// A scripted chat through the real rem5 server, built the way the App builds chat prompts. Records, per turn, how many
/// prompt tokens the server took from its cache and how many it read, and checks that what the user said early is still
/// answered. Opt-in: HARNESS_REM5_LIVE_CHAT=1 (same needs as Rem5ServerTests' live test); the rows go to
/// HARNESS_REM5_LIVE_CHAT_OUT when it is set.
struct Rem5ChatReuseLiveTests {
    static let turns = [
        "これから旅行の相談をします。覚えておいてほしいこと：猫のミケを飼っていて、旅行中は実家の母に預けます。行き先は金沢で、2泊3日です。",
        "金沢で初日に回るとよい場所を3つ、理由と一緒に教えて。",
        "その3つを回る順番と、移動手段はどうするのがいい？",
        "お昼に食べるならどんなものがおすすめ？ 海鮮以外も知りたい。",
        "雨の日に変更するなら、どこを入れ替える？",
        "2日目は少し遠出したい。日帰りで行ける場所の候補を2つ挙げて比べて。",
        "比べた2つのうち、移動が楽な方の一日の流れを書いて。",
        "予算の目安を、宿・食事・移動に分けてざっくり出して。",
        "持ち物で忘れやすいものは？ 冬の場合で。",
        "お土産を5人分買いたい。日持ちするものの候補は？",
        "最初に話した猫の名前と、旅行中に預ける先を確認させて。行き先と日数も。",
        "3日目の午前だけ空いている。帰りの電車までに寄れる所は？",
        "ここまでの3日間の予定を、日ごとに一行ずつにまとめて。",
        "その一行まとめの2日目だけ、もう少し詳しく書き直して。",
        "混雑を避けるコツを3つ。",
        "最後に、2日目に行く場所として最終的に何を選んだか、一言で。"
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_CHAT"] == "1"))
    func aLongChatReusesThePromptTheServerAlreadyRead() async throws {
        let model = "rem5:{home}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
        try await Rem5Server.shared.ensureRunning(model: try #require(Rem5Server.modelPath(from: model)))
        var project = HarnessProject(name: "旅行の相談", summary: "雑談", targets: [.macOS], stage: .design, progress: 0,
                                     currentActivity: "相談中", workItems: [], activity: [], conversation: [])
        var rows: [[String: Any]] = []
        for (index, text) in Self.turns.enumerated() {
            project.conversation.append(ConversationMessage(role: .user, content: text))
            let request = InferenceRequest(runtime: .backburner, modelIdentifier: model,
                                           messages: ProjectPromptBuilder.messages(for: project, isChat: true),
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
            project.conversation.append(ConversationMessage(role: .assistant, content: answer))
        }
        if let out = ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_CHAT_OUT"] {
            try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted]).write(to: URL(fileURLWithPath: out))
        }
        await ModelRuntimes.shared.shutdown()
        let recall = try #require(rows[10]["answer"] as? String)
        #expect(recall.contains("ミケ") && recall.contains("金沢"), "\(recall)")
    }
}

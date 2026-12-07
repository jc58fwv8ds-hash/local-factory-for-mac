import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// A scripted 制作 conversation with a connected source folder, through the real rem5 server and the App's own steps
/// (accept the instruction, collect and select the source, build the prompt, record the answer). Some turns name a file,
/// which narrows the source the App sends; one asks only to rephrase, which sends none. Records, per turn, the source the
/// App chose and how many prompt tokens the server took from its cache and how many it read. Opt-in:
/// HARNESS_REM5_LIVE_SOURCE=1 (same needs as Rem5ServerTests' live test); the rows go to HARNESS_REM5_LIVE_SOURCE_OUT.
struct Rem5SourceReuseLiveTests {
    static let turns = [
        "接続したフォルダのコードの全体構成を説明して。覚えておいてほしいこと：この道具は「パイロット」と呼ぶことにする。",
        "検証まわりの流れを短く説明して。",
        "SuiteTaskRunner.swift は何をしている？",
        "エラー処理で気になる点はある？",
        "さっきの返答をもっと短く言い直して。",
        "ProjectTaskVerification の検証手順を教えて。",
        "テストを足すならどこから手をつける？",
        "ClarifyStage と SuiteCommand の関係は？",
        "ここまでの話を短くまとめて。",
        "最初に決めた、この道具の呼び名は？",
        "SuiteTaskRunner.swift に戻って、改善案を一つ。",
        "全体の改善案を優先順に3つ。"
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_SOURCE"] == "1"))
    func aConnectedFolderConversationReusesThePromptTheServerAlreadyRead() async throws {
        try await Self.run(editing: false)
    }

    /// The same conversation while the folder changes, as when the person edits code between turns: before turn 4 the
    /// last file the App sends gets a new line near its top, before turn 8 the first one does.
    /// Opt-in: HARNESS_REM5_LIVE_SOURCE_EDITS=1; rows to HARNESS_REM5_LIVE_SOURCE_OUT.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_SOURCE_EDITS"] == "1"))
    func aChangingFolderOnlyRereadsFromTheChangedFile() async throws {
        try await Self.run(editing: true)
    }

    static func insert(_ line: String, into file: URL) throws {
        var lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        lines.insert(line, at: min(2, lines.count))
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    static func run(editing: Bool) async throws {
        let model = "rem5:{home}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf"
        // a fixed copy of real code: this checkout's HarnessKernelPilot sources (31 files, more than the source budget)
        let original = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/HarnessKernelPilot")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rem5-source-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: original, to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await Rem5Server.shared.ensureRunning(model: try #require(Rem5Server.modelPath(from: model)))
        let selection = ModelSelection(identifier: model, displayName: "Qwen4", runtime: .backburner)
        var project = HarnessProject(name: "検証パイロット", summary: "検証用のコマンドラインツール", targets: [.macOS], stage: .design,
                                     progress: 0, currentActivity: "相談中", workItems: [], activity: [], conversation: [])
        var rows: [[String: Any]] = []
        var sent: [String] = []
        for (index, text) in Self.turns.enumerated() {
            var edited = ""
            if editing, index == 4, let last = sent.last {
                edited = last
                try insert("// 2026-12-07: 失敗時はログを残してから終了する", into: folder.appendingPathComponent(last))
            }
            if editing, index == 8, let first = sent.first {
                edited = first
                try insert("// 2026-12-07: 入力の検証を先に行う", into: folder.appendingPathComponent(first))
            }
            let workItem = ProjectInferenceWorkflow.accept(instruction: text, workItemID: UUID(), in: &project)
            let snapshot = try await ProjectSourceContextCollector().collect(
                path: folder.path, budget: SourceContextBudgetPolicy.budget(for: selection))
            let chosen = SourceContextSelectionPolicy.select(snapshot, for: project)
            if index == 0 { sent = snapshot.files.map(\.relativePath) }
            ProjectInferenceWorkflow.preparedSourceContext(chosen, in: &project)
            let request = InferenceRequest(runtime: .backburner, modelIdentifier: model,
                                           messages: ProjectPromptBuilder.messages(for: project, sourceContext: chosen.snapshot),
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
            let answer = ConversationResponseText.visibleText(raw)
            let timings = reply["timings"] as? [String: Any] ?? [:]
            let cached = timings["cache_n"] as? Int ?? -1
            let read = timings["prompt_n"] as? Int ?? -1
            let files = chosen.snapshot?.files.count ?? 0
            let characters = chosen.snapshot?.files.reduce(0) { $0 + $1.content.count } ?? 0
            rows.append(["turn": index, "strategy": "\(chosen.strategy)", "files": files, "source_chars": characters, "edited": edited,
                         "cached": cached, "read": read, "prompt_ms": timings["prompt_ms"] as? Double ?? -1,
                         "seconds": Date().timeIntervalSince(started), "answer": String(answer.prefix(300))])
            print("SOURCE turn \(index) \(edited.isEmpty ? "" : "edited \(edited) ")\(chosen.strategy) \(files) files: cached \(cached) read \(read) \(String(answer.prefix(60)).replacingOccurrences(of: "\n", with: " "))")
            ProjectInferenceWorkflow.complete(response: answer, model: selection, workItemID: workItem, in: &project)
        }
        if let out = ProcessInfo.processInfo.environment["HARNESS_REM5_LIVE_SOURCE_OUT"] {
            try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted]).write(to: URL(fileURLWithPath: out))
        }
        await ModelRuntimes.shared.shutdown()
        let recall = try #require(rows[9]["answer"] as? String)
        #expect(recall.contains("パイロット"), "\(recall)")
    }
}

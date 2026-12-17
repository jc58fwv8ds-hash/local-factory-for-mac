import Foundation
import HarnessCore
import HarnessExecution

/// Diagnosis-to-repair loop (2026-12-17): the model observes a jailed work root
/// through the read-only toolbox, submits whole-file edits, and the harness runs
/// a fixed check command after every edit, returning only its pass/fail and
/// output tail as execution evidence. The harness contains no diagnosis or
/// repair logic and no task-specific branches; what to change is the model's job.
/// Edits are jailed to the root, credential-shaped paths are refused, and the
/// check command is a fixed argv supplied by the runner (never a shell string
/// from the model).
package enum RepairStage {
    package struct CheckResult: Sendable {
        package var passed: Bool
        package var outputTail: String
        package init(passed: Bool, outputTail: String) {
            self.passed = passed; self.outputTail = outputTail
        }
    }

    package struct Outcome: Sendable {
        package var checkPassed: Bool
        package var summary: String?
        package var confidence: Double?
        package var edits: Int
        package var observations: [AnalysisStage.ObservationRecord]
        package var checkHistory: [Bool]
        package var modelCalls: Int
        package var parseRepairs: Int
        package var seconds: Double
    }

    struct Edit: Decodable { var path: String; var content: String }
    struct Finish: Decodable { var summary: String; var confidence: Double }
    struct Action: Decodable {
        var action: String
        var request: ObservationRequest?
        var edit: Edit?
        var finish: Finish?
    }

    static let protocolText = """
    あなたはMac実環境の解析と修理を担当するエージェントです。症状の原因を証拠で特定し、\
    ファイルを直して、実行チェックを通すこと。推測で直さないこと。当たり前の確認箇所を先に当てること。

    返答はJSONオブジェクト1つだけ。前後に文章を付けない。
    観測: {"action":"observe","request":{"kind":"list","path":"."}}
      kind は list / read / search / plist / crash / metadata / command（読み取り専用）。
    編集: {"action":"edit","edit":{"path":"相対パス","content":"ファイル全体の新しい内容"}}
      編集のたびに実行チェックが走り、合否と出力末尾が返る。チェックの中身は見えない。
    完了: {"action":"finish","finish":{"summary":"根本原因と直した内容を1〜3文で","confidence":0.0から1.0}}
      チェックが通っていないのに完了と主張しないこと。通らない場合はその旨を summary に書くこと。
    """

    package static func run(objective: String, root: URL, model: String,
                            maxObservations: Int = 12, maxEdits: Int = 4,
                            check: @Sendable () async -> CheckResult) async throws -> Outcome {
        let started = Date()
        let toolbox = ObservationToolbox(root: root, allowLiveCommands: false)
        let listing = await toolbox.perform(ObservationRequest(kind: "list", path: "."))
        var messages: [InferenceMessage] = [
            .init(role: .system, content: protocolText),
            .init(role: .user, content: """
            依頼:
            \(objective)

            作業ルートの一覧（中身はまだ見ていない。観測して確かめること）:
            \(listing.text)

            観測は最大 \(maxObservations) 回、編集は最大 \(maxEdits) 回まで。
            """),
        ]
        var records: [AnalysisStage.ObservationRecord] = []
        var calls = 0, repairs = 0, edits = 0
        var checkHistory: [Bool] = []
        var lastCheckPassed = false

        func outcome(summary: String?, confidence: Double?) -> Outcome {
            Outcome(checkPassed: lastCheckPassed, summary: summary, confidence: confidence,
                    edits: edits, observations: records, checkHistory: checkHistory,
                    modelCalls: calls, parseRepairs: repairs,
                    seconds: Date().timeIntervalSince(started))
        }

        while true {
            let raw = try await DogfoodLocalProposalRunner.collect(.init(
                runtime: .ollama, modelIdentifier: model, messages: messages,
                maximumOutputTokens: 4_096, temperature: 0))
            calls += 1
            guard let action = parseAction(raw) else {
                repairs += 1
                if repairs > 2 { return outcome(summary: nil, confidence: nil) }
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "返答をJSONとして読めなかった。observe / edit / finish のJSONオブジェクト1つだけを返すこと。"))
                continue
            }
            switch action.action {
            case "finish":
                return outcome(summary: action.finish?.summary,
                               confidence: action.finish?.confidence)
            case "observe":
                guard let request = action.request, records.count < maxObservations else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "観測は使えないか上限に達した。編集するか finish を提出すること。"))
                    continue
                }
                let result = await toolbox.perform(request)
                records.append(.init(kind: request.kind,
                    detail: [request.path, request.pattern, request.name]
                        .compactMap { $0 }.joined(separator: " "),
                    ok: result.ok, bytes: result.bytes, truncated: result.truncated))
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "観測結果（\(request.kind)、残り観測 \(maxObservations - records.count) 回）:\n\(result.text)"))
            case "edit":
                guard let edit = action.edit, edits < maxEdits else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "編集は使えないか上限に達した。finish を提出すること。"))
                    continue
                }
                edits += 1
                let applied = applyEdit(edit, root: root)
                messages.append(.init(role: .assistant, content: raw))
                if let error = applied {
                    messages.append(.init(role: .user, content:
                        "編集は適用されなかった: \(error)。残り編集 \(maxEdits - edits) 回。"))
                    continue
                }
                let result = await check()
                lastCheckPassed = result.passed
                checkHistory.append(result.passed)
                messages.append(.init(role: .user, content: """
                編集を適用した。実行チェック: \(result.passed ? "PASS" : "FAIL")（残り編集 \(maxEdits - edits) 回）
                出力末尾:
                \(result.outputTail)
                \(result.passed ? "チェックが通った。finish を提出すること。" : "出力を見て原因を切り分け、直すこと。")
                """))
            default:
                repairs += 1
                if repairs > 2 { return outcome(summary: nil, confidence: nil) }
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "action は observe / edit / finish のどれか。JSON1つだけを返すこと。"))
            }
        }
    }

    /// Whole-file edit, jailed to root. Returns an error string, or nil on success.
    static func applyEdit(_ edit: Edit, root: URL) -> String? {
        let path = edit.path
        guard !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
            return "path must be relative and stay inside the work root"
        }
        let lowered = path.lowercased()
        let credentialShaped = [".env", ".pem", ".key", "credential", "secret", "id_rsa"]
        guard !credentialShaped.contains(where: { lowered.contains($0) }) else {
            return "credential-shaped paths are refused"
        }
        guard edit.content.utf8.count <= 200_000 else { return "content too large" }
        let destination = root.appendingPathComponent(path).standardizedFileURL
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        guard destination.path.hasPrefix(rootPath + "/") else {
            return "path escapes the work root"
        }
        do {
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try edit.content.write(to: destination, atomically: true, encoding: .utf8)
            return nil
        } catch {
            return "write failed: \(error)"
        }
    }

    static func parseAction(_ raw: String) -> Action? {
        guard let start = raw.firstIndex(of: "{") else { return nil }
        var depth = 0, inString = false, escaped = false
        var index = start
        while index < raw.endIndex {
            let character = raw[index]
            if inString {
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
            } else if character == "\"" { inString = true }
            else if character == "{" { depth += 1 }
            else if character == "}" {
                depth -= 1
                if depth == 0 {
                    return try? JSONDecoder().decode(
                        Action.self, from: Data(raw[start...index].utf8))
                }
            }
            index = raw.index(after: index)
        }
        return nil
    }
}

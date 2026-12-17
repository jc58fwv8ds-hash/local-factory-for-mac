import Foundation
import HarnessCore
import HarnessExecution

/// Analysis loop (2026-12-17): the model investigates an evidence root through the
/// read-only `ObservationToolbox` and submits a structured diagnosis. The harness
/// executes observations, enforces the step budget and parses the reply — it does
/// not diagnose, rank hypotheses, or repair anything. Method reminders in the prompt
/// are generic (look at the obvious places first, cite evidence, state what cannot
/// be determined); no task-specific knowledge lives here.
package enum AnalysisStage {
    package struct EvidenceRef: Codable, Equatable, Sendable {
        package var file: String
        package var line: Int?
        package var quote: String
        package var supports: String?
    }

    package struct RuledOut: Codable, Equatable, Sendable {
        package var hypothesis: String
        package var why: String
    }

    package struct Diagnosis: Codable, Equatable, Sendable {
        package var rootCause: String
        package var evidence: [EvidenceRef]
        package var ruledOut: [RuledOut]
        package var unknowns: [String]
        package var nextAction: String
        package var confidence: Double
    }

    package struct ObservationRecord: Codable, Equatable, Sendable {
        package var kind: String
        package var detail: String
        package var ok: Bool
        package var bytes: Int
        package var truncated: Bool
    }

    package struct Outcome: Sendable {
        package var diagnosis: Diagnosis?
        package var rawFinal: String
        package var observations: [ObservationRecord]
        package var observationTexts: [String] = []
        package var modelCalls: Int
        package var parseRepairs: Int
        package var seconds: Double
    }

    struct Action: Decodable {
        var action: String
        var request: ObservationRequest?
        var diagnosis: Diagnosis?
    }

    static let protocolText = """
    あなたはMac実環境の解析を担当するエージェントです。依頼に対して、証拠を自分で観測してから診断してください。
    推測で結論を出さないこと。当たり前の確認箇所（ログ、クラッシュレポート、画面・要素の状態、設定ファイル、\
    仕様書の抜粋があればそれ）を先に当て、仮説は証拠で棄却しながら絞ること。\
    証拠で分けられないことは断定せず unknowns に書くこと。

    返答はJSONオブジェクト1つだけ。前後に文章を付けない。

    観測したいとき:
    {"action":"observe","request":{"kind":"list","path":"."}}
    kind は list / read / search / plist / crash / metadata / command。
    - list: {"kind":"list","path":"相対パス"}
    - read: {"kind":"read","path":"相対パス","startLine":1,"lineCount":200}（行番号付きで返る）
    - search: {"kind":"search","pattern":"文字列","path":"相対パス"}（大文字小文字を区別しない部分一致）
    - plist: {"kind":"plist","path":"相対パス","keyPath":"a.b.0"}（keyPath省略で最上位キー一覧）
    - crash: {"kind":"crash","path":"相対パス"}（.ips の要約: 例外・終了理由・落ちたスレッドのフレーム）
    - metadata: {"kind":"metadata","path":"相対パス"}
    - command: {"kind":"command","name":"power"}（読み取り専用の許可リストのみ。使えるかは実行結果で分かる）

    診断を提出するとき:
    {"action":"diagnose","diagnosis":{
      "rootCause":"根本原因を1〜3文で。分けられない場合はその旨を含める",
      "evidence":[{"file":"相対パス","line":行番号,"quote":"その行に実在する文字列","supports":"何を裏付けるか"}],
      "ruledOut":[{"hypothesis":"棄却した仮説","why":"棄却の根拠"}],
      "unknowns":["証拠では決められないこと"],
      "nextAction":"次に取る手当て（安全で可逆なものから）",
      "confidence":0.0から1.0}}
    evidence の quote は観測で実際に見た文字列をそのまま写すこと。見ていない行を引用しない。
    """

    package static func run(objective: String, root: URL, model: String,
                            maxObservations: Int = 12,
                            allowLiveCommands: Bool = false) async throws -> Outcome {
        let started = Date()
        let toolbox = ObservationToolbox(root: root, allowLiveCommands: allowLiveCommands)
        let listing = await toolbox.perform(ObservationRequest(kind: "list", path: "."))
        var messages: [InferenceMessage] = [
            .init(role: .system, content: protocolText),
            .init(role: .user, content: """
            依頼:
            \(objective)

            証拠ルートの一覧（中身はまだ見ていない。観測して確かめること）:
            \(listing.text)

            観測は最大 \(maxObservations) 回まで。まず当たり前の確認箇所から当てること。
            """),
        ]
        var records: [ObservationRecord] = []
        var observationTexts: [String] = []
        var calls = 0
        var repairs = 0
        var rawFinal = ""

        while true {
            let raw = try await DogfoodLocalProposalRunner.collect(.init(
                runtime: .ollama, modelIdentifier: model, messages: messages,
                maximumOutputTokens: 1_536, temperature: 0))
            calls += 1
            rawFinal = raw
            guard let action = parseAction(raw) else {
                repairs += 1
                if repairs > 2 {
                    return Outcome(diagnosis: nil, rawFinal: rawFinal, observations: records, observationTexts: observationTexts,
                                   modelCalls: calls, parseRepairs: repairs,
                                   seconds: Date().timeIntervalSince(started))
                }
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "返答をJSONとして読めなかった。{\"action\":\"observe\",...} か "
                    + "{\"action\":\"diagnose\",...} のJSONオブジェクト1つだけを返すこと。"))
                continue
            }
            if action.action == "diagnose", let diagnosis = action.diagnosis {
                return Outcome(diagnosis: diagnosis, rawFinal: rawFinal, observations: records, observationTexts: observationTexts,
                               modelCalls: calls, parseRepairs: repairs,
                               seconds: Date().timeIntervalSince(started))
            }
            guard action.action == "observe", let request = action.request else {
                repairs += 1
                if repairs > 2 {
                    return Outcome(diagnosis: nil, rawFinal: rawFinal, observations: records, observationTexts: observationTexts,
                                   modelCalls: calls, parseRepairs: repairs,
                                   seconds: Date().timeIntervalSince(started))
                }
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "action は observe（request付き）か diagnose（diagnosis付き）のどちらか。JSON1つだけを返すこと。"))
                continue
            }
            if records.count >= maxObservations {
                // Budget spent: one forced diagnosis turn, observations no longer accepted.
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "観測の上限に達した。これまでに見た証拠だけで diagnose を提出すること。"
                    + "決められないことは unknowns に書く。"))
                let finalRaw = try await DogfoodLocalProposalRunner.collect(.init(
                    runtime: .ollama, modelIdentifier: model, messages: messages,
                    maximumOutputTokens: 1_536, temperature: 0))
                calls += 1
                return Outcome(diagnosis: parseAction(finalRaw)?.diagnosis, rawFinal: finalRaw,
                               observations: records, observationTexts: observationTexts, modelCalls: calls, parseRepairs: repairs,
                               seconds: Date().timeIntervalSince(started))
            }
            let result = await toolbox.perform(request)
            observationTexts.append(String(result.text.prefix(4_000)))
            records.append(ObservationRecord(
                kind: request.kind,
                detail: [request.path, request.pattern, request.name, request.process]
                    .compactMap { $0 }.joined(separator: " "),
                ok: result.ok, bytes: result.bytes, truncated: result.truncated))
            messages.append(.init(role: .assistant, content: raw))
            let remaining = maxObservations - records.count
            messages.append(.init(role: .user, content:
                "観測結果（\(request.kind)、残り観測 \(remaining) 回）:\n\(result.text)"))
        }
    }

    /// First balanced JSON object in the reply, decoded as an Action. Tolerant of
    /// code fences and surrounding prose; strict about the shape itself.
    static func parseAction(_ raw: String) -> Action? {
        guard let start = raw.firstIndex(of: "{") else { return nil }
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < raw.endIndex {
            let character = raw[index]
            if inString {
                if escaped { escaped = false }
                else if character == "\\" { escaped = true }
                else if character == "\"" { inString = false }
            } else if character == "\"" {
                inString = true
            } else if character == "{" {
                depth += 1
            } else if character == "}" {
                depth -= 1
                if depth == 0 {
                    let slice = String(raw[start...index])
                    return try? JSONDecoder().decode(Action.self, from: Data(slice.utf8))
                }
            }
            index = raw.index(after: index)
        }
        return nil
    }
}

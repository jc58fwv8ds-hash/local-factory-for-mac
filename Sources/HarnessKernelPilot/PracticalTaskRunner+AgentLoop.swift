import Foundation
import HarnessCore
import HarnessExecution
import TaskOrchestrator

/// One model-driven work loop over a jailed root: observe → edit → harness
/// verification → repair from diagnostics, until the model reports done
/// with verification passing, or a budget runs out.
/// Widened from private: called from PracticalTaskRunner.swift, nothing outside the module could reach either either way.
final class AgentLoop {
    let root: URL // Widened from private: used by applyEdits too (PracticalTaskRunner+AgentLoopEdits.swift), nothing outside the module could reach either either way.
    let instruction: String // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.
    let context: String // Widened from private: used by the Observation extension too, nothing outside the module could reach either either way.
    let model: String // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.
    let evidence: URL // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.
    let verifyCommands: [[String]] // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    let policy: PracticalTaskRunner.EditPolicy // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.
    private let toolbox: ObservationToolbox
    /// New-app runs stage screen generation: once a non-build
    /// verification (acceptance) passes, the declared types freeze as
    /// the contract and later batches are one file at a time, each
    /// build-checked before the next.
    let stagedAfterFreeze: Bool // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.
    private let stateSummaryPath: String?
    let baselinePath: String? // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    let acceptanceTests: [String] // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    let captureBaseline: Bool // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.

    var messages: [InferenceMessage] = [] // Widened from private: used by the Observation extension too, nothing outside the module could reach either either way.
    var modelCalls = 0 // Widened from private: used by the Observation extension too, nothing outside the module could reach either either way.
    var observations = 0 // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    var editRounds = 0 // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    var verifyRounds: [[String: Any]] = [] // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    private var lastVerifyPassed = false
    private var editedPaths: [String] = []
    /// Observation signatures since the last applied edit, and how many
    /// observations have passed without one. A model that keeps reading
    /// (including re-reading the same slice) burns its budget and its
    /// context before writing anything; the harness says so, in-band,
    /// instead of letting the loop discover it at the cap.
    private var observationSignatures: Set<String> = []
    private var observationsSinceEdit = 0
    /// Rejected edit batches (nothing applied, no verification run) do
    /// not consume the edit/verify round budget — that budget exists to
    /// bound verification cycles, and a find-string mismatch is not
    /// one. They get their own cap so a rejection loop still ends.
    var rejectedEdits = 0 // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    /// The last rejected submission verbatim. A deterministic model can
    /// resubmit the identical rejected batch forever; naming the repeat
    /// (and the exact way out) breaks the loop.
    private var lastRejectedSubmission = ""
    private var repeatedRejections = 0
    /// Signature of the last failing verification report and how many
    /// rounds in a row produced it. The same diagnostics after an edit
    /// mean the edit did not address them (or oscillated); the harness
    /// says so and sends the model back to the actual declarations
    /// instead of letting it flip between two guesses.
    private var lastFailureSignature = ""
    private var repeatedFailures = 0
    /// Settled state handed between runs (see PracticalRunStateSummary).
    var stateSummary = PracticalRunStateSummary() // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    var gatedObservations = 0 // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    /// Test results before the first edit, and at the last verify.
    var baseline = PracticalTestResults.Outcome() // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    var baselineCaptured = false // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    var lastOutcome = PracticalTestResults.Outcome() // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    var lastNewFailures: [String] = [] // Widened from private: used by the Verification extension too, nothing outside the module could reach either either way.
    /// Frozen declared-type contract (staged runs), once the core
    /// passes acceptance. New types defined by later batches join it.
    var contractTypes: Set<String>? // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.

    /// Output allowance per call; with the prompt budget below this stays
    /// inside the model route's 32,768-token scope guard
    /// (promptBytes/2 + output <= 32,768). The split favours prompt room
    /// over output room: edit batches are capped well under this output
    /// allowance, while a prompt budget that is too small makes
    /// compaction stub what the model just read and sends it back to
    /// re-read the same files in a loop.
    static let outputTokens = 6_144 // Widened from private: used by collect() in PracticalTaskRunner+AgentLoopObservation.swift too, nothing outside the module could reach either either way.
    /// Budgets are the harness's, not the model's: defaults suit a small
    /// task, and a supervisor running a larger one raises them explicitly
    /// (recorded in the summary) instead of the loop silently allowing
    /// unbounded work. Clamped so a typo cannot remove the bound.
    private let maximumModelCalls: Int
    private let maximumObservations: Int
    private let maximumEditRounds: Int

    init(root: URL, instruction: String, context: String, model: String,
         evidence: URL, verifyCommands: [[String]],
         policy: PracticalTaskRunner.EditPolicy,
         stagedAfterFreeze: Bool = false,
         stateSummaryPath: String? = nil,
         baselinePath: String? = nil,
         acceptanceTests: [String] = [],
         captureBaseline: Bool = true) {
        self.root = root
        self.instruction = instruction
        self.context = context
        self.model = model
        self.evidence = evidence
        self.verifyCommands = verifyCommands
        self.policy = policy
        self.stagedAfterFreeze = stagedAfterFreeze
        self.stateSummaryPath = stateSummaryPath
        self.baselinePath = baselinePath
        self.acceptanceTests = acceptanceTests
        self.captureBaseline = captureBaseline
        self.toolbox = ObservationToolbox(root: root)
        self.maximumModelCalls = Self.budget(
            "PRACTICAL_MAX_MODEL_CALLS", default: 48, range: 8...160)
        self.maximumObservations = Self.budget(
            "PRACTICAL_MAX_OBSERVATIONS", default: 28, range: 4...120)
        self.maximumEditRounds = Self.budget(
            "PRACTICAL_MAX_EDIT_ROUNDS", default: 10, range: 2...40)
    }

    private static func budget(
        _ key: String, default fallback: Int, range: ClosedRange<Int>
    ) -> Int {
        guard let raw = ProcessInfo.processInfo.environment[key],
              let value = Int(raw) else { return fallback }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    struct EditItem: Decodable { // Widened from private: used by applyEdits too, nothing outside the module could reach either either way.
        var path: String
        var content: String?
        var find: String?
        var replace: String?
        var delete: Bool?
    }

    struct Action: Decodable { // Widened from private: used by parseAction() in PracticalTaskRunner+AgentLoopVerification.swift too, nothing outside the module could reach either either way.
        var action: String
        var request: ObservationRequest?
        var edits: [EditItem]?
        var summary: String?
    }

    func run() async throws -> [String: Any] {
        let started = Date()
        try instruction.write(
            to: evidence.appendingPathComponent("instruction.txt"),
            atomically: true, encoding: .utf8)
        let listing = await toolbox.perform(ObservationRequest(kind: "list", path: "."))
        if let stateSummaryPath,
           let data = try? Data(contentsOf: URL(fileURLWithPath: stateSummaryPath)),
           let loaded = try? JSONDecoder().decode(
               PracticalRunStateSummary.self, from: data) {
            stateSummary = loaded
            // Summaries written before the fully-described rule may
            // list huge files whose capped declarations settle
            // nothing; drop those entries instead of gating them.
            stateSummary.generatedFiles.removeAll {
                $0.declarations.count >= 160
            }
            appendEvidence(
                "observations.log",
                "[state-summary] loaded \(loaded.generatedFiles.count) files, "
                    + "\(loaded.passingAcceptanceTests.count) passing acceptance tests\n")
        }
        if stagedAfterFreeze, contractTypes == nil,
           !stateSummary.passingAcceptanceTests.isEmpty {
            contractTypes = declaredTypesInTree()
            appendEvidence(
                "observations.log",
                "[type-contract] frozen at start from state summary "
                    + "(\((contractTypes ?? []).count) types)\n")
        }
        await captureBaselineIfNeeded()
        let handoff = stateSummary.generatedFiles.isEmpty
            && stateSummary.passingAcceptanceTests.isEmpty
            && stateSummary.knownDiagnostics.isEmpty
            ? ""
            : "\n\n" + stateSummary.rendered()
                + "\n要約に載っているファイルは再観測できない（診断が名指しした場合を除く）。"
                + "宣言は要約のものを使い、編集へ進むこと。"
        let baselineNote = baselineCaptured
            ? "\n編集前のテスト基準: 合格\(baseline.passing.count)件・失敗\(baseline.failing.count)件。"
                + "編集前は合格していたテストを落としたら新規失敗として最優先で直すこと。"
            : ""
        messages = [
            .init(role: .system, content: Self.protocolText),
            .init(role: .user, content: """
            依頼:
            \(instruction)

            \(context)

            作業ルートの一覧（中身はまだ見ていない。観測して確かめること）:
            \(listing.text)

            既存コードの宣言一覧（ハーネスが機械的に抽出したもの。既にある型・関数はこれを使い、\
            同じ役割の型を新しく作らないこと。詳細は観測で確かめること）:
            \(declarationIndex())

            観測は最大 \(maximumObservations) 回、編集と検証の往復は最大 \(maximumEditRounds) 回まで。
            まず当たり前の確認箇所（README、関係するコード、テスト）から読むこと。\(handoff)\(baselineNote)
            """),
        ]

        var parseRepairs = 0
        var scopeRetries = 0
        var connectionRetries = 0
        var doneSummary: String?
        while modelCalls < maximumModelCalls {
            compactMessages()
            let raw: String
            do {
                raw = try await collect()
            } catch {
                let description = String(describing: error)
                if description == "scope", scopeRetries < 2 {
                    // The model route refuses an over-budget prompt. That
                    // is recoverable: compact harder and ask again,
                    // instead of losing the whole run to one oversized
                    // context.
                    scopeRetries += 1
                    compactMessages(budget: 24_000)
                    appendEvidence(
                        "observations.log",
                        "[scope-retry \(scopeRetries)] prompt over budget; compacted harder\n")
                    continue
                }
                if description.contains("connectionFailed"), connectionRetries < 6 {
                    // The local model server can stop mid-run (its own
                    // memory guard does this under pressure). Waiting
                    // and asking again lets a supervisor restart it
                    // without losing the run's state.
                    connectionRetries += 1
                    appendEvidence(
                        "observations.log",
                        "[connection-retry \(connectionRetries)] model server unreachable; waiting 30s\n")
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    continue
                }
                throw error
            }
            guard let action = Self.parseAction(raw) else {
                parseRepairs += 1
                guard parseRepairs <= 3 else {
                    throw PracticalTaskRunner.Failure.agent(
                        "モデルの返答をJSONとして読めない状態が続いた")
                }
                // Never echo a huge unparseable reply back into the
                // prompt: a truncated mega-edit is exactly what caused
                // the overflow, and its bytes teach nothing.
                let echoed = raw.count > 3_000
                    ? "（\(raw.count)文字の返答はJSONとして読めなかったため省略した）"
                    : raw
                messages.append(.init(role: .assistant, content: echoed))
                messages.append(.init(role: .user, content:
                    "返答をJSONとして読めなかった。{\"action\":\"observe\",...} / "
                        + "{\"action\":\"edit\",\"edits\":[...]} / "
                        + "{\"action\":\"done\",\"summary\":\"...\"} のJSONオブジェクト1つだけを返すこと。"
                        + "大きな編集は途中で切れる。1回のeditは合計12,000文字以内・最大3ファイルに分け、"
                        + "中核から順に提出すること。"))
                continue
            }
            parseRepairs = 0
            switch action.action {
            case "observe":
                guard let request = action.request else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "observe には request が必要。JSON1つだけを返すこと。"))
                    continue
                }
                // Settled files from the state summary are not
                // re-observed: the declarations are already pinned in
                // the prompt, and re-reading them is exactly how
                // continuation runs burned their budget. The gate is
                // deterministic and consumes no observation budget;
                // diagnostics naming the file lift it.
                if let path = request.path,
                   ["read", "metadata", "list"].contains(request.kind),
                   let settled = stateSummary.generatedFiles.first(
                       where: { $0.path == path }),
                   !stateSummary.knownDiagnostics.contains(where: {
                       $0.contains(path)
                           || $0.contains((path as NSString).lastPathComponent)
                   }) {
                    gatedObservations += 1
                    appendEvidence(
                        "observations.log",
                        "[gated] re-observation of settled \(path) refused\n")
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "\(path) は確定済み事項に載っているため再観測できない"
                            + "（観測予算は消費していない）。宣言は次の通り:\n"
                            + settled.declarations.joined(separator: "\n")
                            + "\nこの宣言を使って編集へ進むこと。"
                            + "診断がこのファイルを名指ししたら観測できる。"))
                    continue
                }
                guard observations < maximumObservations else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "観測の上限に達した。これまでに見た内容で edit するか、検証が通っていれば done を提出すること。"))
                    continue
                }
                // Reading without writing is the dominant failure mode
                // on larger tasks: the model re-reads files it already
                // saw (compaction took the bytes) and never edits. Cap
                // observations per edit round; an applied edit resets
                // the allowance, so repair work can read again.
                guard observationsSinceEdit < 16 else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "編集なしの観測が16回続いたため、これ以上の観測は受け付けない。"
                        + "これまでに見た内容と宣言一覧で、まず中核から edit を提出すること。"
                        + "編集が適用されれば観測は再びできる。"))
                    continue
                }
                observations += 1
                observationsSinceEdit += 1
                let signature = [
                    request.kind, request.path ?? "", request.pattern ?? "",
                    request.startLine.map(String.init) ?? "",
                    request.lineCount.map(String.init) ?? "",
                    request.keyPath ?? "", request.name ?? "",
                ].joined(separator: "|")
                let isDuplicate = observationSignatures.contains(signature)
                observationSignatures.insert(signature)
                // A repeat of the exact same observation since the last
                // edit returns no new information; say so instead of
                // spending context on the same bytes again. (After an
                // edit the signatures reset: re-reading changed files is
                // legitimate.)
                let resultText: String
                let resultOK: Bool
                let resultBytes: Int
                if isDuplicate {
                    resultText = "同じ観測をこの編集ラウンドで既に行っている。"
                        + "内容は変わっていない。必要な箇所が文脈から省略されているなら、"
                        + "search で絞るか startLine を変えて狭く読むこと。"
                        + "関係箇所を読んだら編集へ進むこと。"
                    resultOK = true
                    resultBytes = resultText.utf8.count
                } else {
                    let result = await toolbox.perform(request)
                    resultOK = result.ok
                    resultBytes = result.bytes
                    // The toolbox caps its own output; do not cut it a
                    // second time in silence — a silent cut is what made
                    // models re-read the same file in slices.
                    if result.text.count > 12_000 {
                        resultText = String(result.text.prefix(12_000))
                            + "\n…（観測結果は12,000文字で切り捨てた。全\(result.text.count)文字。"
                            + "続きは startLine を変えて読むか search で絞ること）"
                    } else {
                        resultText = result.text
                    }
                }
                appendEvidence(
                    "observations.log",
                    "[\(observations)] \(request.kind) \(request.path ?? "") "
                        + "\(request.pattern ?? "") ok=\(resultOK) bytes=\(resultBytes)"
                        + "\(isDuplicate ? " duplicate" : "")\n")
                var nudge = ""
                if observationsSinceEdit >= 8 {
                    nudge = "\n（観測が\(observationsSinceEdit)回続いている。"
                        + "依頼・受け入れ条件・関係コードを読んだら、まず中核から編集して検証を回すこと。"
                        + "プロジェクト設定ファイル等は診断が指すまで読まないこと）"
                }
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "観測結果（\(request.kind)、残り観測 \(maximumObservations - observations) 回）:\n"
                        + resultText + nudge))
            case "edit":
                guard let edits = action.edits, !edits.isEmpty else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "edit には edits（1件以上）が必要。JSON1つだけを返すこと。"))
                    continue
                }
                guard editRounds < maximumEditRounds else {
                    throw PracticalTaskRunner.Failure.agent(
                        "編集と検証の往復が上限（\(maximumEditRounds)）に達し、検証が通らなかった")
                }
                guard rejectedEdits < 16 else {
                    throw PracticalTaskRunner.Failure.agent(
                        "編集の却下が上限（16）に達し、適用できなかった")
                }
                messages.append(.init(role: .assistant, content: raw))
                do {
                    let applied = try applyEdits(edits, round: editRounds + 1)
                    editRounds += 1
                    editedPaths.append(contentsOf: applied)
                    observationSignatures.removeAll()
                    observationsSinceEdit = 0
                    let verification = await verify(round: editRounds)
                    lastVerifyPassed = verification.passed
                    // Type-contract freeze: the moment a non-build
                    // verification (acceptance) passes — or everything
                    // passes — the declared types become the contract
                    // later (screen) code may reference, one file at
                    // a time, each build-checked before the next.
                    var freezeNote = ""
                    if stagedAfterFreeze, contractTypes == nil,
                       verification.passed
                           || verification.exitCodes.dropFirst().contains(0) {
                        contractTypes = declaredTypesInTree()
                        let contractText = (contractTypes ?? []).sorted()
                            .joined(separator: "\n")
                        try? contractText.write(
                            to: evidence.appendingPathComponent("type-contract.txt"),
                            atomically: true, encoding: .utf8)
                        freezeNote = "中核が受け入れを合格したため型契約を凍結した"
                            + "（宣言済み型\((contractTypes ?? []).count)件）。"
                            + "以後の編集は1ファイルずつ提出し、ビルド確認を通してから次へ進むこと。"
                            + "宣言に無い型の使用は差し戻される。"
                    }
                    updateStateSummary(
                        applied: applied, verification: verification)
                    if !freezeNote.isEmpty {
                        messages.append(.init(role: .user, content: freezeNote))
                    }
                    var guidance = verification.passed
                        ? "依頼を満たしているか自分で確認し、満たしていれば done を、不足があれば観測・編集を続けること。"
                        : "診断を読んで原因を特定し、必要な箇所だけを直すこと。推測で広範囲を書き換えないこと。"
                    if verification.passed {
                        lastFailureSignature = ""
                        repeatedFailures = 0
                    } else {
                        let signature = verification.report
                            .components(separatedBy: "\n")
                            .filter { $0.contains("error:") || $0.contains("✘") }
                            .joined(separator: "\n")
                        if signature == lastFailureSignature, !signature.isEmpty {
                            repeatedFailures += 1
                        } else {
                            lastFailureSignature = signature
                            repeatedFailures = 1
                        }
                        if repeatedFailures >= 2 {
                            guidance += "同じ診断が\(repeatedFailures)回続いている。"
                                + "推測で書き換えを繰り返さず、診断が名指しする型・関数・ファイルの"
                                + "実際の宣言を観測で確かめてから、その宣言に合わせて直すこと。"
                        }
                    }
                    messages.append(.init(role: .user, content: """
                    編集を適用した: \(applied.joined(separator: ", "))
                    検証結果: \(verification.passed ? "合格" : "不合格")
                    \(verification.report)
                    \(guidance)
                    """))
                } catch {
                    rejectedEdits += 1
                    lastVerifyPassed = false
                    stateSummary.recordRejection(String(describing: error))
                    persistStateSummary()
                    let fingerprint = PracticalAnchorDiagnostics.fingerprint(
                        edits: edits.map {
                            (path: $0.path, find: $0.find,
                             replace: $0.replace, content: $0.content)
                        })
                    if fingerprint == lastRejectedSubmission {
                        repeatedRejections += 1
                    } else {
                        lastRejectedSubmission = fingerprint
                        repeatedRejections = 1
                    }
                    var message =
                        "編集を適用できなかった（何も変更していない）: \(error)\n"
                        + "find は現在のファイルにちょうど1回だけ現れる文字列にすること。"
                        + "現在の内容を観測で確かめてから再提出すること。"
                    if repeatedRejections >= 2 {
                        message += "同じ編集を\(repeatedRejections)回繰り返し提出している。"
                            + "そのままでは何度出しても却下される。対象ファイルを観測し、"
                            + "現在の正確な文字列をfindに使うか、小さいファイルなら"
                            + "contentで全文を置換すること。"
                    }
                    messages.append(.init(role: .user, content: message))
                }
            case "done":
                // Completion is verification passing, or — when the
                // supervisor named the acceptance tests and a baseline
                // exists — every acceptance test passing with zero new
                // failures, even if pre-existing failures remain.
                let acceptanceComplete = baselineCaptured
                    && !acceptanceTests.isEmpty
                    && acceptanceTests.allSatisfy {
                        lastOutcome.passing.contains($0)
                    }
                    && lastNewFailures.isEmpty
                if (lastVerifyPassed || acceptanceComplete), editRounds > 0 {
                    doneSummary = action.summary ?? ""
                    if let claim = action.summary, !claim.isEmpty {
                        stateSummary.inferences = [String(claim.prefix(500))]
                        persistStateSummary()
                    }
                } else {
                    messages.append(.init(role: .assistant, content: raw))
                    messages.append(.init(role: .user, content:
                        "検証が合格していない状態では done を受け付けない。"
                        + "編集して検証を通してから done を提出すること。"))
                    continue
                }
            default:
                messages.append(.init(role: .assistant, content: raw))
                messages.append(.init(role: .user, content:
                    "action は observe / edit / done のどれか。JSON1つだけを返すこと。"))
                continue
            }
            if doneSummary != nil { break }
        }
        stateSummary.observations = observations
        stateSummary.editRounds = editRounds
        stateSummary.rejectedEdits = rejectedEdits
        stateSummary.gatedObservations = gatedObservations
        persistStateSummary()
        guard let doneSummary else {
            throw PracticalTaskRunner.Failure.agent(
                "モデル呼び出し上限（\(maximumModelCalls)）に達し、完了しなかった")
        }
        return [
            "instruction": instruction,
            "model": model,
            "startedAt": ISO8601DateFormatter().string(from: started),
            "seconds": Date().timeIntervalSince(started),
            "modelCalls": modelCalls,
            "observations": observations,
            "editRounds": editRounds,
            "rejectedEdits": rejectedEdits,
            "gatedObservations": gatedObservations,
            "baseline": [
                "captured": baselineCaptured,
                "passing": baseline.passing.count,
                "failing": baseline.failing.count,
            ],
            "newFailuresFinal": lastNewFailures,
            "contractFrozen": contractTypes != nil,
            "stateSummary": evidence
                .appendingPathComponent("state-summary.json").path,
            "budgets": [
                "modelCalls": maximumModelCalls,
                "observations": maximumObservations,
                "editRounds": maximumEditRounds,
            ],
            "verifyRounds": verifyRounds,
            "finalVerifyPassed": lastVerifyPassed,
            "editedPaths": editedPaths,
            "doneSummary": doneSummary,
        ]
    }

}

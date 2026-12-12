import Foundation
import HarnessCore
import TaskOrchestrator

/// One code change asked for in the chat (2026-10-08): the orchestrated run over the whole package, shown as a card under
/// the user's message, applied or reverted from the card. Nothing touches the project before "適用する".
@MainActor
@Observable
final class ChatChange: Identifiable {
    enum Status: Equatable {
        /// Before building: writing the questions, then waiting for the user's answers (ChatQuestions).
        case asking
        case running
        case ready
        case applied
        case failed(String)
        case discarded
    }

    let id: UUID              // the user message that asked for the change
    let instruction: String
    /// When the build began, for the remaining time.
    var runStartedAt: Date?
    /// The running job, for the card's 止める.
    var task: Task<Void, Never>?
    var status: Status = .running
    var proposals: [FileChangeProposal] = []
    /// Reasons to look closely (要確認), from signals that predicted false successes in the measured suites.
    var cautions: [String] = []
    /// Concrete cases for the user to confirm (ExampleCheckStage): measured results on the final code and before it.
    var examples: [ChatExample] = []
    /// True while the example check and the examiner run after the card is shown.
    var isChecking = false
    /// The previous proposal's cases answered 違う: run again on this one and offered as a protected test.
    var seeds: [ChatExample] = []
    var runRecord: URL?
    /// Up to three points to settle before building, with the user's answers (empty answer = おまかせ).
    var questions: [ClarifyQuestions.Point] = []
    @ObservationIgnored var applied: [(FileChangeProposal, GitFileCheckpoint?)] = []
    /// Claimed synchronously (before any `await`) at the top of `applyChatChange`, so the automatic apply that now
    /// follows every ready card (item 6) and a manual "適用する" click racing it cannot both apply the same change.
    @ObservationIgnored var isApplying = false

    init(id: UUID, instruction: String) {
        self.id = id
        self.instruction = instruction
    }
}

/// One case shown as "この動きで合っていますか": the situation and value in the user's words, the measured result after the
/// change (and before it, when the old code could run it), and other readings of the request as follow-up instructions.
struct ChatExample: Identifiable, Equatable {
    enum Answer: Equatable { case right, wrong }
    let id = UUID()
    let situation: String
    let quantity: String
    let after: String
    let before: String?
    let alternatives: [String]
    /// How the case is run (Swift), kept so a 違う case can become a protected test after the correction (backlog #39).
    var setup: String = ""
    var expression: String = ""
    var answer: Answer?

    /// The follow-up instruction for one alternative, with the case it is about.
    func instruction(for alternative: String) -> String {
        "「\(situation)」のとき、\(quantity)は今の修正では \(after) です。\(alternative)"
    }
}

extension WorkspaceStore {
    /// A chat message can change code when the project is connected to a Swift package and the orchestrated run is on.
    var chatCodeChangeContext: (service: any OrchestratedEditing, root: String, model: ModelSelection)? {
        guard workspaceMode == .code, let service = chatOrchestratorOverride ?? OrchestratedRunSettings().service,
              let root = library.selectedRecord?.sourceLocation,
              FileManager.default.fileExists(atPath: URL(fileURLWithPath: root).appendingPathComponent("Package.swift").path),
              let model = (project.selectedModel ?? WorkspaceStore.automaticModel), model.runtime == .ollama || model.runtime == .backburner else { return nil }
        return (service, root, model)
    }

    /// Starts a code change from the chat. A follow-up while the previous change is still a proposal refines it: the
    /// previous instruction and the new one run together on the unchanged project, and the old card is withdrawn.
    func submitChatCodeChange(_ text: String, images: [InferenceImage]) -> Bool {
        startChatCodeChange(text, images: images, capturesCorrection: true)
    }

    /// `capturesCorrection`: a typed follow-up after 違う is remembered as a convention; a chosen alternative already was.
    private func startChatCodeChange(_ text: String, images: [InferenceImage], capturesCorrection: Bool) -> Bool {
        guard let context = chatCodeChangeContext else { return false }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        var instruction = cleaned
        var seeds: [ChatExample] = []
        // Not one whose automatic apply (item 6) has already been claimed: that apply is not cancellation-aware, so
        // discarding it here to merge would just have it reappear as `.applied` moments later with the old instruction.
        let pending = chatChanges.values.first(where: { $0.status == .ready && !$0.isApplying })
        // Auto-apply (item 6) means a change is almost always `.applied` by the time its examples get answered, not
        // still `.ready`; the 違う examples it carries and a typed correction on them are still this project's to
        // remember either way, whichever of the two `previous` turns out to be.
        let previous = pending ?? chatChanges.values.filter { $0.status == .applied }
            .max { ($0.runStartedAt ?? .distantPast) < ($1.runStartedAt ?? .distantPast) }
        if let previous {
            seeds = previous.examples.filter { $0.answer == .wrong && !$0.expression.isEmpty }
            // A typed correction after 違う on one of its examples is a convention of this project too.
            if capturesCorrection, let wrong = previous.examples.first(where: { $0.answer == .wrong }) {
                rememberConvention("「\(wrong.situation)」のとき: \(cleaned)")
            }
        }
        if let pending {
            pending.status = .discarded
            instruction = pending.instruction + "\n\n追加の指示: " + cleaned
        } else {
            // Already applied: the new instruction may continue that change, on the project as it now is (2026-11-04).
            if let previous {
                instruction = "今回の指示: " + cleaned + "\n\n直前に反映した変更の指示(今回の指示がその続きなら、反映済みの内容を活かして足りない所だけ直す。作り直さない): "
                    + String(previous.instruction.prefix(1_500))
            }
            if let conventions = project.conventions, !conventions.isEmpty {
                instruction += "\n\nこのプロジェクトでこれまでに確かめた決まり(守ること):\n"
                    + conventions.suffix(10).map { "- " + $0 }.joined(separator: "\n")
            }
        }
        // The builder model reads text only: the text recognized in attached images goes with the instruction.
        let recognized = images.compactMap(\.recognizedText).map { transcript in
            "【添付画像「\(transcript.displayName)」の文字】\n" + transcript.lines.map(\.text).joined(separator: "\n")
        }
        if !recognized.isEmpty { instruction += "\n\n" + recognized.joined(separator: "\n\n") }

        let message = ConversationMessage(role: .user, content: cleaned, origin: .user,
                                          visualAttachments: images.map(\.descriptor))
        library.updateSelectedProject { $0.conversation.append(message) }
        persist()
        let change = ChatChange(id: message.id, instruction: instruction)
        change.seeds = seeds
        chatChanges[message.id] = change
        // A new request is asked about first; a follow-up refines a proposal and is built at once.
        if seeds.isEmpty, !instruction.contains("\n\n追加の指示: ") {
            change.status = .asking
            change.task = Task { await askBeforeBuilding(change, context: context) }
        } else {
            change.task = Task { await runChatChange(change, context: context) }
        }
        return true
    }

    func runChatChange(_ change: ChatChange,
                               context: (service: any OrchestratedEditing, root: String, model: ModelSelection)) async {
        change.runStartedAt = Date()
        do {
            let outcome = try await context.service.proposeEdit(rootPath: context.root, relativePath: "",
                                                                instruction: change.instruction, model: context.model)
            guard change.status == .running else { return }
            var proposals: [FileChangeProposal] = []
            for item in outcome.changes {
                if let original = item.original {
                    proposals.append(try await fileEditor.makeProposal(
                        document: EditableSourceDocument(relativePath: item.relativePath, content: original),
                        proposedContent: item.proposed))
                } else {
                    proposals.append(try await fileEditor.makeCreationProposal(rootPath: context.root,
                        relativePath: item.relativePath, proposedContent: item.proposed))
                }
            }
            change.proposals = proposals
            change.runRecord = outcome.runRecord
            change.cautions = Self.chatChangeCautions(record: outcome.runRecord, instruction: change.instruction)
            change.examples = Self.chatExamples(record: outcome.runRecord)
            if let start = change.runStartedAt { JobTimeEstimates().record("code", seconds: Date().timeIntervalSince(start)) }
            change.status = .ready
            // 検証(ビルド・テスト)済みの通常のファイル変更は、確認待ちで止めずに適用してよい(2026-12-10本人決定、項目6)。
            // カードの「取り消す」でいつでも戻せる。不可逆な操作(削除・署名・公開・外部送信)はこの経路を通らない。
            appendAssistantNote("修正案ができました(\(proposals.count) ファイル、テスト合格)。反映します。"
                + (change.cautions.isEmpty ? "" : " 要確認の点が \(change.cautions.count) つあります。")
                + " 気になるときはカードの「取り消す」で戻せます。")
            await applyChatChange(change)
            if var post = outcome.postCheck {
                // Every change is checked after its card is shown (2026-10-10).
                post.seeds = change.seeds.map { ["situation": $0.situation, "quantity": $0.quantity, "setup": $0.setup,
                                                 "expression": $0.expression] }
                change.isChecking = true
                let service = context.service
                let root = context.root
                Task {
                    let updated = await service.postChecks(post)
                    change.isChecking = false
                    // 修正自体は直前で既に適用済み(項目6)なので、ここに戻ってくる頃には .ready ではなく .applied になっている。
                    guard let updated, change.status == .ready || change.status == .applied else { return }
                    change.cautions = Self.chatChangeCautions(record: updated, instruction: change.instruction)
                    change.examples = Self.chatExamples(record: updated)
                    await self.addAgreedTest(from: updated, to: change, root: root)
                }
            }
        } catch {
            guard change.status == .running else { return }
            // A refusal by the normal model is retried once with the catalog's fallback (code changes keep the normal
            // model otherwise).
            let settings = purposeSettings
            if ModelRefusal.looksLikeRefusal(error.localizedDescription),
               let fallback = settings.catalog.option(id: settings.catalog.codeRefusalFallback, for: .writing)?.selection,
               fallback != context.model {
                await runChatChange(change, context: (context.service, context.root, fallback))
                return
            }
            change.status = .failed(error.localizedDescription)
            appendAssistantNote("修正案を作れませんでした。プロジェクトは変更していません。\n\(error.localizedDescription)")
        }
    }

    /// The cases the user corrected, as a protected test file of the project, verified on the tested copy (backlog #39).
    func addAgreedTest(from record: URL, to change: ChatChange, root: String) async {
        let result = (try? JSONSerialization.jsonObject(with: Data(contentsOf: record))) as? [String: Any] ?? [:]
        guard let agreed = ((result["exampleCheck"] as? [String: Any])?["agreedTest"]) as? [String: String],
              let path = agreed["path"], let content = agreed["content"],
              change.status == .ready || change.status == .applied else { return }
        let existing = try? String(contentsOf: URL(fileURLWithPath: root).appendingPathComponent(path), encoding: .utf8)
        let made: FileChangeProposal?
        if let existing {
            made = try? await fileEditor.makeProposal(document: EditableSourceDocument(relativePath: path, content: existing),
                                                      proposedContent: content)
        } else {
            made = try? await fileEditor.makeCreationProposal(rootPath: root, relativePath: path, proposedContent: content)
        }
        guard let made else { return }
        change.cautions.append("「違う」と答えた場面の正しい動きを、今後の修正で崩れないようにテスト(\(path))として一緒に追加します")
        guard change.status == .ready else {
            // 本体の修正は既に適用済み(項目6)。この追加のテストファイルだけ単独で同じように適用する。
            guard let projectID = library.selectedRecord?.id else { return }
            change.proposals.append(made)
            _ = await applyOneMoreProposal(made, to: change, root: root, projectID: projectID)
            return
        }
        change.proposals.append(made)
    }

    /// Applies a single proposal that arrived after the rest of the change was already applied (addAgreedTest, item 6).
    private func applyOneMoreProposal(_ proposal: FileChangeProposal, to change: ChatChange, root: String, projectID: UUID) async -> Bool {
        let checkpoint = try? await gitCheckpointProvider.create(rootPath: root, proposal: proposal)
        do {
            try await fileEditor.apply(rootPath: root, proposal: proposal)
        } catch {
            if let checkpoint { await gitCheckpointProvider.discard(checkpoint) }
            appendAssistantNote("要確認のテストファイル(\(proposal.relativePath))は追加できませんでした: \(error.localizedDescription)")
            return false
        }
        change.applied.append((proposal, checkpoint))
        recordAppliedFileChange(AppliedFileChange(proposal: proposal, checkpoint: checkpoint), projectID: projectID)
        return true
    }

    static func chatExamples(record: URL) -> [ChatExample] {
        let result = (try? JSONSerialization.jsonObject(with: Data(contentsOf: record))) as? [String: Any] ?? [:]
        let rows = ((result["exampleCheck"] as? [String: Any])?["examples"] as? [[String: Any]]) ?? []
        return rows.compactMap { row in
            guard let situation = row["situation"] as? String, let quantity = row["quantity"] as? String,
                  let after = row["after"] as? String else { return nil }
            return ChatExample(situation: situation, quantity: quantity, after: after, before: row["before"] as? String,
                               alternatives: row["alternatives"] as? [String] ?? [], setup: row["setup"] as? String ?? "",
                               expression: row["expression"] as? String ?? "")
        }
    }

    func answerExample(_ example: ChatExample, in change: ChatChange, _ answer: ChatExample.Answer) {
        guard let index = change.examples.firstIndex(where: { $0.id == example.id }) else { return }
        change.examples[index].answer = answer
    }

    /// A chosen alternative refines the pending proposal like a typed follow-up (the previous instruction runs again with it).
    @discardableResult
    func chooseAlternative(_ alternative: String, for example: ChatExample) -> Bool {
        rememberConvention("「\(example.situation)」のとき: \(alternative)")
        return startChatCodeChange(example.instruction(for: alternative), images: [], capturesCorrection: false)
    }

    func forgetConvention(_ convention: String) {
        library.updateSelectedProject { $0.conventions = ($0.conventions ?? []).filter { $0 != convention } }
        persist()
    }

    /// Keeps the 20 most recent conventions of the selected project, without duplicates.
    func rememberConvention(_ convention: String) {
        library.updateSelectedProject { project in
            var list = (project.conventions ?? []).filter { $0 != convention }
            list.append(convention)
            project.conventions = Array(list.suffix(20))
        }
        persist()
    }

    /// Applies every file of the change; if one fails, the files already applied are reverted (all or nothing).
    func applyChatChange(_ change: ChatChange) async {
        guard change.status == .ready, !change.isApplying,
              let record = library.selectedRecord, let root = record.sourceLocation else { return }
        change.isApplying = true
        defer { change.isApplying = false }
        change.applied = []
        do {
            for proposal in change.proposals {
                let checkpoint = try? await gitCheckpointProvider.create(rootPath: root, proposal: proposal)
                do {
                    try await fileEditor.apply(rootPath: root, proposal: proposal)
                } catch {
                    if let checkpoint { await gitCheckpointProvider.discard(checkpoint) }
                    throw error
                }
                change.applied.append((proposal, checkpoint))
                // 他の復元ポイント(おまかせ・連続制作)と同じ一覧・一括巻き戻しに乗せる(2026-12-10本人決定、項目6)。
                recordAppliedFileChange(AppliedFileChange(proposal: proposal, checkpoint: checkpoint), projectID: record.id)
            }
            change.status = .applied
            appendAssistantNote("適用しました(\(change.proposals.count) ファイル)。取り消すときはカードの「取り消す」を押してください。")
        } catch {
            let stuck = await revertApplied(change, root: root, projectID: record.id)
            if stuck.isEmpty {
                presentNotice("適用できませんでした。変更は元に戻しました: \(error.localizedDescription)", kind: .information)
            } else {
                // Never "元に戻しました" while a file is still changed: the card stays applied so 取り消す can retry them.
                change.status = .applied
                appendAssistantNote("適用できませんでした(\(error.localizedDescription))。次のファイルは元に戻せず、修正後のままです: "
                    + stuck.joined(separator: "、") + "。カードの「取り消す」でもう一度戻すか、ファイルを確かめてください。")
            }
        }
    }

    func revertChatChange(_ change: ChatChange) async {
        guard change.status == .applied, let record = library.selectedRecord, let root = record.sourceLocation else { return }
        let stuck = await revertApplied(change, root: root, projectID: record.id)
        guard stuck.isEmpty else {
            appendAssistantNote("一部を元に戻せませんでした。次のファイルは修正後のままです: " + stuck.joined(separator: "、")
                + "。もう一度「取り消す」を押すと、残りだけを戻します。")
            return
        }
        change.status = .ready
        appendAssistantNote("取り消しました。プロジェクトは修正前の状態です。")
    }

    func discardChatChange(_ change: ChatChange) {
        // Once the automatic apply (item 6) has claimed the change, it is not cancellation-aware and would finish
        // and overwrite `.discarded` with `.applied` moments later; `取り消す` (revertChatChange) is the way back
        // once it settles, so a discard arriving in that narrow window is simply not honored.
        guard !change.isApplying, change.status == .ready || change.status == .running || change.status == .asking
        else { return }
        change.task?.cancel()
        change.status = .discarded
    }

    /// Reverts the applied files in reverse order. Returns the files that could not be reverted ("path(理由)"); those stay in
    /// `change.applied` with their checkpoints, so a later 取り消す retries exactly them.
    private func revertApplied(_ change: ChatChange, root: String, projectID: UUID) async -> [String] {
        var stuck: [(FileChangeProposal, GitFileCheckpoint?)] = [], reasons: [String] = []
        for (proposal, checkpoint) in change.applied.reversed() {
            do {
                try await fileEditor.revert(rootPath: root, proposal: proposal)
                if let checkpoint { await gitCheckpointProvider.discard(checkpoint) }
                recordRevertedFileChange(AppliedFileChange(proposal: proposal, checkpoint: checkpoint), projectID: projectID)
            } catch {
                stuck.insert((proposal, checkpoint), at: 0)
                reasons.append("\(proposal.relativePath)(\(error.localizedDescription))")
            }
        }
        change.applied = stuck
        return reasons
    }

    func appendAssistantNote(_ text: String) {
        library.updateSelectedProject { $0.conversation.append(ConversationMessage(role: .assistant, content: text, origin: .localModel)) }
        persist()
    }

    /// 要確認 signals measured on 388 tests-passed runs (2026-10-08; overall false-success rate 22%): repaired before the
    /// tests passed 40%, 9+ mandatory clauses 91%, 4+ boundary words 38%, request over 250 characters 38%; plus the
    /// harness's own leftover and examiner findings.
    static func chatChangeCautions(record: URL, instruction: String) -> [String] {
        let result = (try? JSONSerialization.jsonObject(with: Data(contentsOf: record))) as? [String: Any] ?? [:]
        var cautions = RiskSignals.reasons(repaired: result["modelFirstPass"] as? String == "MODEL_FIRST_PASS_FAIL",
                                           mandatoryClauses: result["mandatoryClauseCount"] as? Int, objective: instruction)
        if let leftover = result["leftoverCheck"] as? [String: Any], let outcome = leftover["outcome"] as? String,
           !outcome.hasPrefix("applied"), let hits = leftover["hits"] as? [[String: Any]], let first = hits.first {
            cautions.append("置き換えた古い処理が \(first["file"] as? String ?? "ほかのファイル") にも残っている可能性があります")
        }
        if let examiner = result["examinerCheck"] as? [String: Any], let confirmed = examiner["confirmed"] as? [String],
           !confirmed.isEmpty, !((examiner["outcome"] as? String) ?? "").hasPrefix("applied") {
            // The concrete value (2026-10-09): one alarm in ten is still the examiner's own misreading, so the card shows what
            // to check in the user's words (BatchExaminerStage.plainExample), e.g. "売上99円をAとBで半分ずつ分ける → 各人の
            // 源泉徴収額が、依頼から計算すると「[5, 4]」、今回の修正では「[5, 5]」", and the user decides in seconds.
            let examples = (examiner["examples"] as? [String]) ?? []
            cautions.append(examples.isEmpty
                ? "検査役のテストが通っていません: " + confirmed.joined(separator: "、")
                : "確かめてほしい点(どちらが正しいか見てください): " + examples.prefix(2).joined(separator: "/"))
        }
        // Rules the examiner wrote that the result breaks: weaker than an alarm (5 of 9 were real on 112 runs).
        if let examiner = result["examinerCheck"] as? [String: Any], let properties = examiner["properties"] as? [String],
           let first = properties.first {
            cautions.append("念のため確かめてください: 検査役が依頼から読んだ決まり「\(first)」に合わない結果がありました")
        }
        return cautions
    }
}

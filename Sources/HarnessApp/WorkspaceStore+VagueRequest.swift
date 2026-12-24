import Foundation
import HarnessCore

extension CodeChatIntent {
    /// 「いい感じに直して」, but not 「だめになったのでよくして」: a trouble is looked for, not decided about.
    static func wantsOnlyBetter(_ text: String) -> Bool { VagueRequest.isVague(text) && !mentionsCrash(text) && !mentionsNotWorking(text) }
}

/// 「いい感じに直して」: what anybody would take is done, what only the person can decide is asked in the chat (VagueRequest).
extension WorkspaceStore {
    /// True when the request says only that it should get better; it is then read here before anything is planned.
    func runsVagueRequest(_ text: String, in id: UUID, root: String) -> Bool {
        let rootURL = URL(fileURLWithPath: root), requests = AutopilotRequests.shared
        // Read before, and its lines still stand there: on with them.
        if VagueRequest.plan(for: text, rootURL: rootURL) != nil {
            chatAutopilot.preparing.remove(id)
            requests.request(text, projectID: id)
            return true
        }
        let words = VagueRequest.words(text)
        guard CodeChatIntent.wantsOnlyBetter(words) else { return false }
        if words != text, autopilotFileEditContext?.projectID != id {
            requests.startsRun(words, chatID: chatAutopilot.asking[id]?.chatID, projectID: id)
        }
        chatAutopilot.preparing.insert(id)
        Task { [weak self] in await self?.readVagueRequest(words, in: id, root: rootURL) }
        return true
    }

    private func readVagueRequest(_ words: String, in id: UUID, root: URL) async {
        let requests = AutopilotRequests.shared, asking = chatAutopilot.asking[id]
        var reading = VagueRequest.nothingRead
        if let question = VagueRequest.question(words, rootURL: root) {
            guard let model = purposeSettings.chosen(.conversation)?.selection ?? project.selectedModel else {
                chatAutopilot.preparing.remove(id)
                return requests.request(words, projectID: id)   // the run says that there is no model
            }
            note("どこをどう直すかは書かれていないので、いまのアプリのコードを読んで、自分で決めて直してよいことと、聞かないと決められないことを分けます。", to: id)
            do {
                reading = VagueRequest.reading(of: try await vagueRequestAnswer(to: question, from: model), request: words, rootURL: root)
            } catch {
                chatAutopilot.preparing.remove(id)
                requests.remembers(words, projectID: id)
                requests.changeRun(projectID: id) { $0.isTold = true }
                note(ModelStop.isOne(error) ? ModelStop.ended(error, model: model.displayName, saved: [], passed: false)
                    : "コードを読む途中で失敗しました(\(error.localizedDescription))。ファイルは、まだ変えていません。「続けて」と書けば、もう一度読むところから始めます。", to: id)
                return endAsking(asking, of: id)
            }
        }
        chatAutopilot.preparing.remove(id)
        note(VagueRequest.note(words, reading), to: id)
        guard reading.rewrites.isEmpty else { return requests.request(VagueRequest.instruction(words, reading.rewrites), projectID: id) }
        requests.forgetRun(projectID: id)
        requests.remembers(words, projectID: id)
        endAsking(asking, of: id)
    }

    /// Asked again when the model stops meanwhile: every request starts its server first.
    private func vagueRequestAnswer(to question: String, from model: ModelSelection) async throws -> String {
        let request = InferenceRequest(runtime: model.runtime, modelIdentifier: model.identifier,
                                       messages: [InferenceMessage(role: .user, content: question)],
                                       maximumOutputTokens: 2_400, structuredOutput: .vagueRequest, minimumContextTokens: 32_768, temperature: 0)
        for _ in 0..<ModelStop.maximumRestarts {
            do { return try await text(of: request) } catch where ModelStop.mayComeBack(error) { continue }
        }
        return try await text(of: request)
    }

    private func text(of request: InferenceRequest) async throws -> String {
        var answer = ""
        for try await piece in await inferenceProvider.events(for: request) { answer += piece }
        return answer
    }

    // MARK: The answers

    /// 「1はA」 in the chat whose project asked: it goes there, whichever mode is chosen. It opens the sheet 「書き込み先を選ぶ」,
    /// which writes nothing by itself.
    var answersVagueRequest: Bool {
        guard chatAutopilotAvailable, composerPurpose == .conversation, let chat = library.selectedRecord, chat.autopilotProjectID != nil else { return false }
        return VagueRequestAnswer(instruction, conversation: chat.project.conversation) != nil
    }

    /// Every answer was 「このままでいい」: that is said, and nothing runs.
    func keepsAsItIs(_ answer: VagueRequestAnswer?, typed: String, in id: UUID) -> Bool {
        guard let answer, answer.request == nil, let kept = answer.keptNote else { return false }
        say(typed, as: .user, in: id)
        say(kept, in: id)
        instruction = ""
        persist()
        return true
    }
}

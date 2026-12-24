import Foundation
import HarnessCore

/// AUTOPILOT from a chat, in two steps that are never one: 「書き込み先を選ぶ」 opens and writes nothing; the run starts only
/// from its button. An ordinary message, a voice turn or an instruction from the iPhone does not come this way.
extension WorkspaceStore {
    /// A chat is open to ask from.
    var chatAutopilotAvailable: Bool { workspaceMode == .chat && selectedProjectIsInMode }

    /// The chat's words, sent with AUTOPILOT chosen: opens the sheet.
    @discardableResult
    func chooseAutopilotDestination() -> Bool {
        let typed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard chatAutopilotAvailable, chatAutopilot.choice == nil, !typed.isEmpty, let chat = library.selectedRecord else { return false }
        if voiceConversation.isActive { voiceConversation.stop() }
        if answersVagueRequest, keepsAsItIs(VagueRequestAnswer(typed, conversation: chat.project.conversation), typed: typed, in: chat.id) { return false }
        guard !visualAttachments.isImporting else {
            presentNotice("画像の読み込みが終わるまで少し待ってね", kind: .information)
            return false
        }
        guard !CodeChatIntent.asksForDevice(typed) else {
            presentNotice("iPhone に入れるときは、CODE でそのプロジェクトを開いて「iPhone に入れて」と書いてください。", kind: .information)
            return false
        }
        guard !autopilotIsBusy else {
            presentNotice(ChatAutopilotWords.busy, kind: .information)
            return false
        }
        let leftOut = documentAttachments.map(\.displayName) + [attachedFolder?.lastPathComponent, attachedVoice?.name].compactMap { $0 }
        guard let choice = AutopilotDestinationChoice(chat: chat, typed: typed, library: library, defaultParent: managedProjectDirectory.location,
                                                      pictures: visualAttachments.items.count, leftOut: leftOut) else {
            presentNotice("何を作るか、何を直すかを書いてから送ってください。", kind: .information)
            return false
        }
        chatAutopilot.choice = choice
        return true
    }

    /// Closed without starting: the words stay at the composer. A request that came meanwhile from elsewhere goes on.
    func closeAutopilotChoice() {
        chatAutopilot.choice = nil
        Task { [weak self] in
            await Task.yield()
            self?.consumePendingAutopilotRequest()
        }
    }

    /// Another place for a new project, picked in the system's own panel.
    func chooseAutopilotParent(for choice: AutopilotDestinationChoice) {
        guard let parent = directorySelector.chooseDirectory(
            message: "この中に「\(choice.folderName)」フォルダを作ります。既存の項目は上書きしません。", prompt: "この場所にする") else { return }
        choice.move(to: parent)
    }

    /// The button of the sheet. What cannot be done is said on the sheet, before anything is made.
    @discardableResult
    func startChatAutopilot(_ choice: AutopilotDestinationChoice) -> Bool {
        guard chatAutopilot.choice === choice, choice.canStart, let destination = choice.destination else { return false }
        guard !autopilotIsBusy else { choice.problem = ChatAutopilotWords.busy; return false }
        guard let chat = library.records.first(where: { $0.id == choice.chatID }) else { return false }
        let isNew = destination == .new
        do {
            let record = isNew ? try makeProject(for: choice) : try existingProject(for: choice)
            guard let root = record.sourceLocation else { throw ChatAutopilotError.folderIsGone }
            let continuation = choice.continues ? autopilotContinuation(of: record) : nil
            guard !choice.continues || continuation != nil else { throw ChatAutopilotError.nothingToContinue(record.project.name) }

            if let index = library.records.firstIndex(where: { $0.id == chat.id }) { library.records[index].autopilotProjectID = record.id }
            chatAutopilot.asking[record.id] = .init(chatID: chat.id)
            chatAutopilot.preparing.insert(record.id)
            if !choice.continues {
                FileChangeAutopilot.setPendingRepair(false, root: root)
                AutopilotRequests.shared.forgetUnfinished(projectID: record.id)
                AutopilotRequests.shared.asks(choice.subject, projectID: record.id)
            }
            let place = "「\(record.project.name)」（\((root as NSString).abbreviatingWithTildeInPath)）"
            say(choice.typed, as: .user, in: chat.id)
            say((isNew ? "新しいプロジェクト\(place)を作りました。" : "書き込み先は\(place)です。")
                + (choice.answer?.keptNote == nil ? "" : "\n") + ChatAutopilotWords.starting(choice.answer), in: chat.id)
            // The project keeps the whole of what it is built from: the chat it points back at may be gone one day.
            say(choice.text, as: .user, in: record.id)
            say("チャット「\(chat.project.name)」からの依頼です。" + ChatAutopilotWords.starts, in: record.id)
            persist()
            if isNew { inspectSource(for: record.id, announcesCompletion: false, detectsChanges: false) }

            var pictures = AutopilotPictures()
            if case .unfinished = continuation {} else { pictures = takeAutopilotPictures() }
            if instruction.trimmingCharacters(in: .whitespacesAndNewlines) == choice.typed { instruction = "" }
            chatAutopilot.choice = nil
            Task { [weak self] in
                await Task.yield()   // this sheet closes first, then the run's own opens
                self?.begin(choice, continuation: continuation, in: record.id, root: root, pictures: pictures, isNew: isNew)
            }
            return true
        } catch {
            choice.problem = error.localizedDescription
            return false
        }
    }

    private func begin(_ choice: AutopilotDestinationChoice, continuation: AutopilotContinuation?, in id: UUID, root: String,
                       pictures: AutopilotPictures, isNew: Bool) {
        switch continuation {
        case .unfinished(let left):
            chatAutopilot.preparing.remove(id)
            note(ChatAutopilotWords.carriesOn(left.count), to: id)
            AutopilotRequests.shared.request(all: left, projectID: id)
        case .last(let last):
            runAutopilot(last, in: id, root: root, pictures: pictures, splits: false)
        case nil:
            // A new app is one plan, and nothing in it can be broken yet.
            runAutopilot(choice.text, in: id, root: root, pictures: pictures, splits: !isNew && !choice.pointsBack, looksForTrouble: !isNew)
        }
    }

    /// The chosen project as it is now: the sheet may have been open for a while.
    private func existingProject(for choice: AutopilotDestinationChoice) throws -> ProjectRecord {
        guard let record = library.activeRecords(of: .code).first(where: { $0.id == choice.chosen?.id }), let root = record.sourceLocation,
              FileManager.default.fileExists(atPath: root) else { throw ChatAutopilotError.folderIsGone }
        return record
    }

    private func makeProject(for choice: AutopilotDestinationChoice) throws -> ProjectRecord {
        try makeIPhoneAppProject(
            from: ProjectDraft(name: choice.name.trimmingCharacters(in: .whitespacesAndNewlines), summary: String(choice.subject.prefix(600))),
            parentDirectory: try choice.chosenParent ?? managedProjectDirectory.prepare(),
            productName: choice.folderName, organizationIdentifier: "local.harness", select: false)
    }

    /// A run is open, about to open, or waiting its turn.
    var autopilotIsBusy: Bool {
        let requests = AutopilotRequests.shared
        return autopilotFileEditContext != nil || isPresentingAutopilotExternalReview || !chatAutopilot.preparing.isEmpty
            || library.records.contains { requests.hasWaiting($0.id) || requests.pending?.projectID == $0.id }
    }

    /// The whole request of a chat has ended, unless another took its place meanwhile.
    func endAsking(_ asking: ChatAutopilotState.Asking?, of projectID: UUID) {
        if chatAutopilot.asking[projectID] == asking { chatAutopilot.asking[projectID] = nil }
    }

    func say(_ text: String, as role: ConversationRole = .assistant, in id: UUID) {
        library.updateProject(id) { $0.conversation.append(ConversationMessage(role: role, content: text, origin: role == .user ? .user : .localModel)) }
    }
}

enum ChatAutopilotError: LocalizedError {
    case folderIsGone, nothingToContinue(String)

    var errorDescription: String? {
        switch self {
        case .folderIsGone: "このプロジェクトのフォルダが見つかりません。別の書き込み先を選んでください。"
        case .nothingToContinue(let name): "「\(name)」には続ける依頼が残っていません。閉じて、直したいことを書いてください。"
        }
    }
}

enum ChatAutopilotWords {
    static let starts = VagueRequestAnswer.runStarts + "必要なファイルを考えて、作って、ビルドとテストで確かめ、うまくいかなければ直します。"
        + "進み具合はここに書きます。止めたいときは開いた画面の「止める」を押してください。"
    /// With what stays as it is by the person's own answer first.
    static func starting(_ answer: VagueRequestAnswer?) -> String { (answer?.keptNote.map { $0 + "\n\n" } ?? "") + starts }
    static let busy = "別の AUTOPILOT が動いているか、順番を待っています。終わってから始めてください。"

    static func carriesOn(_ count: Int) -> String { "分けた依頼のうち、まだできていない \(count) 件を順に進めます。" }

    /// A report written for the project's own screen, for the chat that asked: what to write next is written elsewhere there.
    static func forChat(_ text: String) -> String {
        text.replacingOccurrences(of: "「続けて」と書", with: "AUTOPILOT で「続けて」と書")
            .replacingOccurrences(of: "「iPhone に入れて」と書", with: "CODE のプロジェクト画面で「iPhone に入れて」と書")
            .replacingOccurrences(of: "1つ書いてください(例", with: "1つ、AUTOPILOT で書いてください(例")
    }
}

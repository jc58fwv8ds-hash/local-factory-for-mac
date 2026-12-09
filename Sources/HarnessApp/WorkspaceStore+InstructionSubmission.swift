import Foundation
import HarnessCore

extension WorkspaceStore {
    func submitInstruction() {
        if voiceConversation.isActive {
            voiceConversation.stop()
        }
        guard !visualAttachments.isImporting else {
            presentNotice("画像の読み込みが終わるまで少し待ってね", kind: .information)
            return
        }
        // 文章を書く / 画像を作る: the user's own choice of purpose; no code-change routing and no system-model check.
        if submitPurposeInstruction() { return }
        // 「毎朝8時に…」: booked for later instead of run now (backlog #43).
        if submitScheduleBooking(instruction) {
            instruction = ""
            documentAttachments = []
            attachedFolder = nil
            return
        }
        // 検証完了後の確認待ち(awaitingHarnessReview/awaitingExternalReview)は、インスペクタ側の特定の画面を開かなくても、
        // 会話へ次の指示を送ればそれだけで解除して制作ループを前へ進める(2026-12-09)。以降のどの経路がこの指示を
        // 処理するかに関わらず、ここで必ず解除する。
        unstickCreationLoopAwaitingReview()
        // コード: a request is built 「おまかせ」, its progress written back here (2026-11-10).
        // 「iPhone に入れて」: built, installed and opened on the iPhone, told in the chat (2026-11-11).
        if submitDeviceRun() { return }
        if submitCodeAutopilot() { return }
        if PrimaryInstructionIntentRouter.route(instruction) == .computerOperation {
            if handoffPrimaryInstructionToComputerOperator(instruction) {
                instruction = ""
            }
            return
        }
        // 「◯◯をインストールして」: Homebrew cask candidates on a card; nothing is downloaded until the user picks one (#49).
        if documentAttachments.isEmpty, submitAppInstall(instruction) {
            instruction = ""
            return
        }
        // A change request with an Excel file attached: cell edits previewed on a copy, written to a new file on apply.
        if documentAttachments.contains(where: { $0.kind == "Excel" }), submitSpreadsheetEdit(instruction) {
            instruction = ""
            documentAttachments = []
            return
        }
        // A Word edit with a .docx attached: text replaced in a scratch copy, written to a new file on apply.
        if documentAttachments.contains(where: { $0.kind == "Word" }), submitWordEdit(instruction) {
            instruction = ""
            documentAttachments = []
            return
        }
        // A PDF edit with PDFs attached: operations previewed in memory, written to a new file on apply.
        if documentAttachments.contains(where: { $0.kind == "PDF" }), submitPDFEdit(instruction) {
            instruction = ""
            documentAttachments = []
            return
        }
        // A question about attached tables: SQL by the model, numbers by DuckDB.
        if documentAttachments.contains(where: { ["Excel", "表(CSV)"].contains($0.kind) }), submitAnalysis(instruction) {
            instruction = ""
            documentAttachments = []
            return
        }
        // A rename request with a folder attached: the model writes a rule, the card shows every new name before renaming.
        if attachedFolder != nil, BulkRenameIntent.isRenameRequest(instruction), submitRenameRequest(instruction) {
            instruction = ""
            return
        }
        // A change request on a connected Swift package runs the verified harness and comes back as a card in the chat.
        if PrimaryInstructionIntentRouter.isCodeChangeRequest(instruction), chatCodeChangeContext != nil,
           submitChatCodeChange(instructionWithDocuments(instruction), images: visualAttachments.inferenceImages) {
            instruction = ""
            visualAttachments.clear()
            documentAttachments = []
            return
        }
        // Request-like messages without a keyword: the on-device system model decides (Neural Engine, ~1-4 s). If it is
        // unavailable or unsure, the message stays conversation.
        if chatCodeChangeContext != nil, PrimaryInstructionIntentRouter.mayBeChangeRequest(instruction) {
            let text = instruction
            let images = visualAttachments.inferenceImages
            instruction = ""
            Task { @MainActor in
                if await SystemIntentClassifier.isCodeChange(text) == true,
                   submitChatCodeChange(instructionWithDocuments(text), images: images) {
                    visualAttachments.clear()
                    documentAttachments = []
                    return
                }
                instruction = text
                submitConversationInstruction()
            }
            return
        }
        submitConversationInstruction()
    }

    /// Any validation anywhere sets `creationLoop.phase` to awaitingHarnessReview/awaitingExternalReview, including a
    /// baseline check an おまかせ run makes before it plans anything — so this is not reliably "the user is about to
    /// decide something right now," and was getting stuck there until the one review screen in the inspector was
    /// opened by hand. Sending the next instruction from the chat, whatever it says, is itself the decision to move on
    /// (2026-12-09 handover item 5).
    private func unstickCreationLoopAwaitingReview() {
        let hasContent = !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !documentAttachments.isEmpty || attachedFolder != nil || !visualAttachments.items.isEmpty
        guard hasContent else { return }
        let stuckPhases: Set<CreationLoopPhase> = [.awaitingHarnessReview, .awaitingExternalReview]
        guard stuckPhases.contains(project.creationLoop.phase) else { return }
        library.updateSelectedProject { project in
            CreationLoopWorkflow.acceptedInstruction(in: &project)
        }
        persist()
    }

    private func submitConversationInstruction() {
        let decision = acceptInstruction(
            instruction,
            origin: .user,
            images: visualAttachments.inferenceImages,
            documents: documentAttachments,
            // Chat mode's conversation uses the model chosen for 会話 (2026-11-02); code mode keeps the project's model.
            modelOverride: workspaceMode == .chat ? purposeSettings.chosen(.conversation)?.selection : nil
        )
        if decision.status == .accepted || decision.status == .queued {
            instruction = ""
            documentAttachments = []
        } else {
            presentNotice(decision.message, kind: .information)
        }
    }

    func acceptRemoteInstruction(_ instruction: String) -> RemoteInstructionDecision {
        acceptInstruction(instruction, origin: .remoteUser, images: [])
    }

    func acceptInstruction(
        _ submittedInstruction: String,
        origin: ConversationOrigin,
        images: [InferenceImage],
        documents: [DocumentText] = [],
        modelOverride: ModelSelection? = nil,
        deliveryMode: ConversationDeliveryMode = .screen
    ) -> RemoteInstructionDecision {
        var cleaned = submittedInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return RemoteInstructionDecision(status: .rejected, message: "空の指示は受け付けません")
        }
        let interaction = deliveryMode == .voice
            ? WorkspaceInteractionOperation.submitVoiceTurn
            : .submitInstruction
        if let blocker = interactionBlocker(for: interaction) {
            return RemoteInstructionDecision(
                status: .busy,
                message: interactionMessage(for: blocker)
            )
        }
        guard let record = library.selectedRecord else {
            return RemoteInstructionDecision(
                status: .unavailable,
                message: "Local Factoryでプロジェクトを選択してください"
            )
        }
        // Pictures go to a model that sees them: the chosen one if it does, else the catalog's picture-reading model, switched
        // to by itself (2026-11-12, the user: model switching is the Factory's to do, not the person's).
        var modelOverride = modelOverride
        if !images.isEmpty {
            // a project keeps the selection it was given; the catalog option may say since then that the model reads pictures
            let catalog = purposeSettings.catalog
            let sees = { (model: ModelSelection) in
                VisualModelRoutingPolicy.decision(for: .understandReference,
                                                  capabilities: VisualModelCapabilityResolver.capabilities(for: model)).route == .visionModel
                    || catalog.writing.contains { $0.model == model.identifier && $0.seesPictures == true }
                    || (catalog.conversation ?? []).contains { $0.model == model.identifier && $0.seesPictures == true } }
            if let chosen = modelOverride ?? record.project.selectedModel, sees(chosen) {
                // the chosen model sees pictures
            } else if let reader = pictureReadingModel {
                modelOverride = reader
            } else {
                return RemoteInstructionDecision(status: .unavailable, message: "画像を読めるモデルが入っていません。「AIモデル」で、画像を読めるモデルを入れてください")
            }
        }

        // The conversation keeps only the names; the text goes to the model for this turn (DocumentPromptBuilder).
        if !documents.isEmpty { cleaned += "\n(添付: " + documents.map(\.displayName).joined(separator: "、") + ")" }
        var workItemID = UUID()
        library.updateSelectedProject { project in
            workItemID = ProjectInferenceWorkflow.accept(
                instruction: cleaned,
                workItemID: workItemID,
                origin: origin,
                visualAttachments: images.map(\.descriptor),
                in: &project
            )
        }
        persist(successMessage: origin == .remoteUser
            ? "iPhoneからの指示を受け付けました"
            : "指示を受け付けました")

        guard let selectedModel = modelOverride ?? record.project.selectedModel ?? Self.automaticModel else {
            presentNotice("実行するにはAIモデルを選択してください", kind: .information)
            return RemoteInstructionDecision(
                status: .queued,
                message: "「\(record.project.name)」へ保存しました。AIモデルの選択後に実行できます"
            )
        }
        beginGeneration(
            projectID: record.id,
            workItemID: workItemID,
            model: selectedModel,
            sourcePath: record.sourceLocation,
            images: images,
            documents: documents,
            deliveryMode: deliveryMode
        )
        return RemoteInstructionDecision(
            status: .accepted,
            message: "「\(record.project.name)」でAIが指示を確認しています"
        )
    }

    /// A code change made while documents are attached gets their text, like the text read from attached images.
    func instructionWithDocuments(_ text: String) -> String {
        guard !documentAttachments.isEmpty else { return text }
        return text + "\n\n" + documentAttachments.map { "【添付文書「\($0.displayName)」(\($0.kind))】\n" + String($0.text.prefix(12_000)) }
            .joined(separator: "\n\n")
    }

    func attachDocuments(_ urls: [URL]) {
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                var document = try DocumentReader.read(url)
                document.sourcePath = url.path
                documentAttachments.append(document)
            } catch {
                presentNotice(error.localizedDescription, kind: .information)
            }
        }
    }

    func removeDocument(_ id: UUID) {
        documentAttachments.removeAll { $0.id == id }
    }
}

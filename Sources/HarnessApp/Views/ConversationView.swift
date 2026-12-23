import HarnessCore
import SwiftUI

struct ConversationView: View {
    @Bindable var store: WorkspaceStore
    var onEditPlan: () -> Void = {}

    /// Chat is the center of the project screen (2026-10-08): the whole history is shown; the enclosing ScrollView keeps
    /// the newest message in view.
    private var messages: [ConversationMessage] { store.project.conversation }

    private var lastUserMessageID: UUID? {
        messages.last { $0.role == .user }?.id
    }

    /// Mock Screen 01 entry kinds: You / Factory — Plan / Working / Validation. The wording decides (fixing → Working,
    /// verification outcome → Validation); a message with a change card takes the card's state (ChatChangeCard).
    private func entryKind(for message: ConversationMessage) -> String {
        if message.role == .user { return message.origin == .remoteUser ? "You — iPhone" : "You" }
        if message.origin == .externalReview { return "Factory — Review" }
        let text = message.content
        if text.contains("通りません") || text.contains("検証") && (text.contains("合格") || text.contains("失敗")) {
            return "Factory — Validation"
        }
        if text.contains("直しています") || text.contains("直しました") || text.contains("取りかかります")
            || store.workspaceMode == .code && text.hasSuffix("しています。") {
            return "Factory — Working"
        }
        return "Factory"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !store.hasConfiguredModel {
                FactoryAttention(title: "AIモデルが未接続です。左の MODELS から選んでください。").padding(.vertical, 14)
            }

            if let checkpoint = store.interruptedInferenceCheckpoint {
                InferenceResumeNotice(
                    checkpoint: checkpoint,
                    canResume: store.canResumeInterruptedInference,
                    onResume: store.resumeInterruptedInference,
                    onDiscard: store.discardInterruptedInference
                )
            }

            if messages.isEmpty && !store.isGeneratingSelectedProject {
                Text("下の入力欄から指示すると、選択中のローカルAIとの会話がここに保存されます。")
                    .factoryBody(dim: true)
                    .padding(.vertical, 20)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(messages) { message in
                        entry(message)
                        if message.id == lastUserMessageID, store.workspaceMode != .chat, !store.project.workItems.isEmpty {
                            PlanEntry(store: store, onEdit: onEditPlan)
                        }
                        cards(for: message)
                    }

                    if store.isGeneratingSelectedProject {
                        FactoryEntry(label: "Factory — Working") {
                            FactoryProgress(text: store.generationStatusMessage)
                            if !store.streamingResponse.isEmpty {
                                Text(store.streamingResponse).factoryBody(dim: true).textSelection(.enabled).padding(.top, 10)
                            }
                        }
                    }
                }
                if let performance = store.visibleConversationPerformance {
                    ConversationPerformanceView(performance: performance)
                        .id(performance.responseID)
                }
                if store.replySuggestionContext != nil {
                    ReplySuggestionsView(store: store)
                }
            }
        }
        // No frame around the chat: it is the screen's main content, not one card among others (2026-10-08).
        .onChange(of: store.computerOperator.isBusy) { store.synchronizeReplySuggestions() }
        .onDisappear { store.replySuggestions.cancel() }
    }

    @ViewBuilder private func entry(_ message: ConversationMessage) -> some View {
        if let change = store.chatChanges[message.id], message.role == .assistant {
            ChatChangeCard(change: change, store: store) { text(of: message) }
        } else {
            FactoryEntry(label: entryKind(for: message)) { text(of: message) }
            if let change = store.chatChanges[message.id] {
                ChatChangeCard(change: change, store: store) { EmptyView() }
            }
        }
    }

    @ViewBuilder private func text(of message: ConversationMessage) -> some View {
        if let media = GeneratedMedia.file(inNote: message.content) {
            GeneratedMediaView(url: media)
        } else if message.role == .assistant {
            ExplainedResponseText(
                text: message.content,
                model: store.effectiveModel,
                service: store.termExplanationService,
                isSuspended: store.isGenerating || store.computerOperator.isBusy || store.replySuggestions.isLoading,
                isDim: true
            )
            .id(store.project.id)
            .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
            // Its last line already carries the space below it.
            .padding(.top, FactoryText.entryLineSpacing / 2).padding(.bottom, -FactoryText.entryLineSpacing / 2)
        } else {
            Text(message.content).factoryBody().textSelection(.enabled)
        }
    }

    @ViewBuilder private func cards(for message: ConversationMessage) -> some View {
        if let rename = store.renameChanges[message.id] {
            RenameChangeCard(change: rename, store: store)
        }
        if let word = store.wordChanges[message.id] {
            WordChangeCard(change: word, store: store)
        }
        if let install = store.appInstallChanges[message.id] {
            AppInstallCard(change: install, store: store)
        }
        if let pdf = store.pdfChanges[message.id] {
            PDFChangeCard(change: pdf, store: store)
        }
        if let analysis = store.analysisChanges[message.id] {
            AnalysisChangeCard(change: analysis)
        }
        if let sheet = store.spreadsheetChanges[message.id] {
            SpreadsheetChangeCard(change: sheet, store: store)
        }
        if let image = store.imageChanges[message.id] {
            if case .ready = image.status {} else { ImageChangeCard(change: image) { store.stopImage(image) } }
        }
    }
}

/// The work plan as a thread entry (mock .idx table): numbered rows, thin lines,
/// Done dimmed, Working in production blue. Editing opens the existing editor.
private struct PlanEntry: View {
    @Bindable var store: WorkspaceStore
    let onEdit: () -> Void

    var body: some View {
        FactoryEntry(label: "Factory — Plan") {
            VStack(spacing: 0) {
                ForEach(Array(store.project.workItems.enumerated()), id: \.element.id) { index, item in
                    FactoryIndexLine(number: String(format: "%02d", index + 1), title: item.title,
                                     state: word(item.status),
                                     tone: item.status == .active ? .now : item.status == .completed ? .done : .normal)
                }
            }
            .factoryLine(.top)
            FactoryLinks {
                Button("計画を編集", action: onEdit).disabled(store.isGeneratingSelectedProject)
            }
        }
    }

    private func word(_ status: WorkStatus) -> String {
        switch status {
        case .completed: "Done"
        case .active: "Working"
        case .needsAttention: "Waiting"
        case .pending: "—"
        }
    }
}

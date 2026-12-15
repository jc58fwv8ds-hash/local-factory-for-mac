import HarnessCore
import SwiftUI

struct ConversationView: View {
    @Bindable var store: WorkspaceStore

    /// Chat is the center of the project screen (2026-10-08): the whole history is shown; the enclosing ScrollView keeps
    /// the newest message in view.
    private var visibleMessages: ArraySlice<ConversationMessage> {
        store.project.conversation[...]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !store.hasConfiguredModel {
                Label("AIモデルが未接続です。サイドバーの「AIモデル」から選んでください。", systemImage: "exclamationmark.circle")
                    .font(.harness(.caption, weight: .medium))
                    .foregroundStyle(.orange)
            }

            if let checkpoint = store.interruptedInferenceCheckpoint {
                InferenceResumeNotice(
                    checkpoint: checkpoint,
                    canResume: store.canResumeInterruptedInference,
                    onResume: store.resumeInterruptedInference,
                    onDiscard: store.discardInterruptedInference
                )
            }

            if visibleMessages.isEmpty && !store.isGeneratingSelectedProject {
                FactoryLogoView(height: 112)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                Text("下の入力欄から指示すると、選択中のローカルAIとの会話がここに保存されます。")
                    .font(.harness(.subheadline))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(visibleMessages) { message in
                        ConversationBubble(message: message, store: store)
                        if let change = store.chatChanges[message.id] {
                            ChatChangeCard(change: change, store: store)
                        }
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

                    if store.isGeneratingSelectedProject {
                        StreamingResponseBubble(
                            content: store.streamingResponse,
                            placeholder: store.generationStatusMessage
                        )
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
}

private struct ConversationBubble: View {
    let message: ConversationMessage
    let store: WorkspaceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(message.role == .user ? "YOU" : "FACTORY")
                .font(.system(size: 11, weight: .light))
                .tracking(3.5)
                .foregroundStyle(FactoryDesign.muted)
            VStack(alignment: .leading, spacing: 5) {
                if let messageTitle {
                    HStack(spacing: 6) {
                        Image(systemName: messageSymbol)
                        Text(messageTitle)
                    }
                    .font(.harness(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                }

                if let media = GeneratedMedia.file(inNote: message.content) {
                    GeneratedMediaView(url: media)
                } else if message.role == .assistant {
                    ExplainedResponseText(
                        text: message.content,
                        model: store.effectiveModel,
                        service: store.termExplanationService,
                        isSuspended: store.isGenerating || store.computerOperator.isBusy || store.replySuggestions.isLoading
                    )
                    .id(store.project.id)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(message.content)
                        .font(.harness(.subheadline))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
    }

    private var messageSymbol: String {
        if message.origin == .externalReview {
            return "doc.text.magnifyingglass"
        }
        if message.origin == .remoteUser {
            return "iphone"
        }
        return message.role == .user ? "person.fill" : "sparkles"
    }

    /// Who said it, only where color and place do not already show it.
    private var messageTitle: String? {
        if message.origin == .externalReview {
            return "外部レビュー（参考資料）"
        }
        if message.origin == .remoteUser {
            return "iPhoneからの指示"
        }
        if message.role == .user || GeneratedMedia.isNote(message.content) { return nil }
        return message.modelName?.components(separatedBy: "(").first
    }

    private var messageBackground: Color {
        if message.origin == .externalReview {
            return Color.orange.opacity(0.08)
        }
        return message.role == .user
            ? Color.accentColor.opacity(0.12)
            : Color.primary.opacity(0.045)
    }
}

private struct StreamingResponseBubble: View {
    let content: String
    let placeholder: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .padding(.top, 2)

            Text(content.isEmpty ? placeholder : content)
                .font(.harness(.subheadline))
                .foregroundStyle(content.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 20)
        .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
    }
}

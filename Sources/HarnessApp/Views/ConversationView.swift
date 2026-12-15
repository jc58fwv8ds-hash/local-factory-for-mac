import HarnessCore
import SwiftUI

struct ConversationView: View {
    @Bindable var store: WorkspaceStore
    var onEditPlan: () -> Void = {}

    /// Chat is the center of the project screen (2026-10-08): the whole history is shown; the enclosing ScrollView keeps
    /// the newest message in view.
    private var visibleMessages: ArraySlice<ConversationMessage> {
        store.project.conversation[...]
    }

    private var lastUserMessageID: UUID? {
        visibleMessages.last { $0.role == .user }?.id
    }

    /// Mock Screen 01 entry kinds: You / Factory — Plan / Working / Validation.
    /// A message carrying a change card takes the card's state; otherwise the
    /// wording decides (fixing → Working, verification outcome → Validation).
    private func entryKind(for message: ConversationMessage) -> String {
        if message.role == .user {
            return message.origin == .remoteUser ? "YOU — IPHONE" : "YOU"
        }
        if message.origin == .externalReview { return "FACTORY — REVIEW" }
        if let change = store.chatChanges[message.id] {
            switch change.status {
            case .asking: return "FACTORY — PLAN"
            case .running: return "FACTORY — WORKING"
            case .ready, .applied, .failed: return "FACTORY — VALIDATION"
            case .discarded: return "FACTORY"
            }
        }
        let text = message.content
        if text.contains("通りません") || text.contains("検証") && (text.contains("合格") || text.contains("失敗")) {
            return "FACTORY — VALIDATION"
        }
        if text.contains("直しています") || text.contains("直しました") || text.contains("取りかかります") {
            return "FACTORY — WORKING"
        }
        return "FACTORY"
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
                        ConversationBubble(message: message, store: store, kind: entryKind(for: message))
                        if message.id == lastUserMessageID, store.workspaceMode != .chat,
                           !store.project.workItems.isEmpty {
                            PlanEntry(store: store, onEdit: onEditPlan)
                        }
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
    let kind: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kind)
                .font(.harness(size: 11, weight: .light))
                .tracking(3.5)
                .foregroundStyle(FactoryDesign.muted)
            VStack(alignment: .leading, spacing: 5) {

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
                    .frame(maxWidth: 640, alignment: .leading)
                } else {
                    Text(message.content)
                        .font(.harness(size: 14, weight: .light))
                        .lineSpacing(7)
                        .textSelection(.enabled)
                        .frame(maxWidth: 640, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
    }

}

private struct StreamingResponseBubble: View {
    let content: String
    let placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FACTORY — WORKING")
                .font(.harness(size: 11, weight: .light))
                .tracking(3.5)
                .foregroundStyle(FactoryDesign.muted)
            Text(content.isEmpty ? placeholder : content)
                .font(.harness(size: 14, weight: .light))
                .lineSpacing(7)
                .foregroundStyle(content.isEmpty ? FactoryDesign.dim : FactoryDesign.text)
                .textSelection(.enabled)
                .frame(maxWidth: 640, alignment: .leading)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
    }
}

/// The work plan as a thread entry (mock .idx table): numbered rows, hairlines,
/// Done dimmed, Working in production blue. Editing opens the existing editor.
private struct PlanEntry: View {
    @Bindable var store: WorkspaceStore
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("FACTORY — PLAN")
                    .font(.harness(size: 11, weight: .light))
                    .tracking(3.5)
                    .foregroundStyle(FactoryDesign.muted)
                Spacer()
                Text("\(Int(store.project.progress * 100))%")
                    .font(.harness(size: 11, weight: .light).monospacedDigit())
                    .foregroundStyle(FactoryDesign.muted)
                Button("編集", action: onEdit)
                    .buttonStyle(.plain)
                    .font(.harness(size: 11, weight: .light)).tracking(2.2)
                    .foregroundStyle(FactoryDesign.dim)
                    .hoverGrainShake()
                    .disabled(store.isGeneratingSelectedProject)
            }
            VStack(spacing: 0) {
                ForEach(Array(store.project.workItems.enumerated()), id: \.element.id) { index, item in
                    HStack(alignment: .top, spacing: 0) {
                        Text(String(format: "%02d", index + 1))
                            .font(.harness(size: 10, weight: .light)).tracking(2)
                            .foregroundStyle(Color(white: 0.44))
                            .frame(width: 44, alignment: .leading)
                            .padding(.top, 3)
                        Text(item.title)
                            .font(.harness(size: 13, weight: .light))
                            .foregroundStyle(item.status == .completed ? Color(white: 0.44) : Color(white: 0.84))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(statusWord(item.status))
                            .font(.harness(size: 10, weight: .light)).tracking(2.6)
                            .foregroundStyle(item.status == .active ? FactoryDesign.live : FactoryDesign.muted)
                            .frame(width: 92, alignment: .trailing)
                            .padding(.top, 3)
                    }
                    .padding(.vertical, 8.5)
                    .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
                    .hoverGrainShake()
                }
            }
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
    }

    private func statusWord(_ status: WorkStatus) -> String {
        switch status {
        case .completed: "DONE"
        case .active: "WORKING"
        case .needsAttention: "WAITING"
        case .pending: "—"
        }
    }
}

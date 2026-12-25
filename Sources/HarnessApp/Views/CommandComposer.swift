import PhotosUI
import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

struct CommandComposer: View {
    @Bindable var store: WorkspaceStore
    @State var isShowingImageImporter = false
    @State var isShowingDocumentImporter = false
    @State var isShowingFolderImporter = false
    @State var isShowingVoiceImporter = false
    @State var isShowingPhotoLibrary = false
    @State var photoItems: [PhotosPickerItem] = []
    @FocusState var fieldIsFocused: Bool
    /// The mode row: a plain conversation, or autopilot (the old
    /// 「おまかせで作る」 button, now the mock's Autopilot mode + 作る →).
    @State var autopilotSelected = false
    @AppStorage(StudioLayout.inspectorKey) var isInspectorVisible = false
    @AppStorage(VideoLength.settingKey) var videoSeconds = VideoLength.defaultSeconds
    @AppStorage(VideoSpeech.settingKey) var videoSpeech = VideoSpeech.auto
    @AppStorage(VideoSpeech.scriptKey) private var videoScript = ""

    var instructionIsEmpty: Bool {
        store.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Mock Screen 01: a line above, the kinds of work, the line to write in with 「作る →」, the attachments below.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            attachments
            modesRow.padding(.bottom, 14)
            if store.isGenerating {
                HStack(spacing: 14) {
                    Text(store.generationStatusMessage).factoryCaption()
                    if let start = store.generationStartedAt { RemainingTimeLabel(kind: store.generationJobKind, startedAt: start) }
                }
                .padding(.bottom, 6)
            }
            StageLine(indicator: .shared)
            HStack(spacing: 18) {
                FactoryField(prompt: store.workspaceMode == .chat && !autopilotIsOn ? "メッセージを入力" : "作りたいもの、直したいことを書く",
                             text: $store.instruction, tracking: 0.8, promptColor: Color.black.opacity(0.72), promptSize: 15.5,
                             lineLimit: 1...6, textColor: .black, pipBoyScreen: true, tint: .black)
                    .focused($fieldIsFocused)
                    .accessibilityIdentifier(HarnessAccessibilityID.commandField)
                    .disabled(store.isGenerating)
                    .onSubmit { submit() }
                submitButton
            }
            .contentShape(Rectangle())
            .onTapGesture { fieldIsFocused = true }
            attachRow.padding(.top, 12)
        }
        .padding(.horizontal, 30).padding(.top, 18).padding(.bottom, 22)
        .factoryLine(.top, FactoryDesign.glassLineStrong)
        .crtOverlay()
        // The next message is an ordinary one again, once a run has been started from the chat or the side was changed.
        .onChange(of: store.workspaceMode) { autopilotSelected = false }
        .onChange(of: store.chatAutopilot.choice == nil) { _, isClosed in
            if isClosed, instructionIsEmpty { autopilotSelected = false }
        }
        .fileImporter(
            isPresented: $isShowingImageImporter,
            allowedContentTypes: [.png, .jpeg, .webP, .heic, .heif],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                store.importVisualFiles(urls, source: .filePicker)
            }
        }
        .fileImporter(
            isPresented: $isShowingDocumentImporter,
            allowedContentTypes: DocumentReader.contentTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { store.attachDocuments(urls) }
        }
        .fileImporter(isPresented: $isShowingVoiceImporter, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result { store.attachVoice(url) }
        }
        .fileImporter(isPresented: $isShowingFolderImporter, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { store.attachFolder(url) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !store.isGenerating else { return false }
            let folders = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            folders.first.map(store.attachFolder)
            let voices = urls.filter(WorkspaceStore.isVoiceFile)
            voices.first.map(store.attachVoice)
            let files = urls.filter { !folders.contains($0) && !voices.contains($0) }
            let documents = files.filter(DocumentReader.isDocument)
            let images = files.filter { !DocumentReader.isDocument($0) }
            if !documents.isEmpty { store.attachDocuments(documents) }
            if !images.isEmpty { store.importVisualFiles(images, source: .dragAndDrop) }
            return true
        }
    }


    /// What goes with the next instruction, above the kinds of work.
    @ViewBuilder private var attachments: some View {
        VisualAttachmentStrip(session: store.visualAttachments) { store.removeVisualAttachment($0) }
        ForEach(store.documentAttachments) { document in
            attachment(document.displayName, "\(document.kind)・\(document.summary)", help: "添付をやめる") { store.removeDocument(document.id) }
        }
        if let voice = store.attachedVoice {
            attachment(voice.name, (voice.seconds.map { "\(Int($0.rounded())) 秒　" } ?? "") + "次の動画のセリフになります(口の動きを合わせます)",
                       help: "音声ファイルの添付をやめる") { store.removeVoice() }
        }
        if store.workspaceMode == .chat, store.composerPurpose == .video, videoSpeech == .script, store.attachedVoice == nil {
            scriptEditor
        }
        if let folder = store.attachedFolder {
            attachment(folder.lastPathComponent, "「名前を連番にして」のように頼めます", help: "フォルダの添付をやめる") { store.attachedFolder = nil }
        }
        if store.voiceConversation.showsStatus {
            VoiceConversationStatus(store: store).padding(.bottom, 14)
        } else if store.voiceCapture.showsStatus {
            VoiceTranscriptStatus(store: store).padding(.bottom, 14)
        }
    }

    /// An attached file: name, what was read or what it is for, and the way to take it off.
    private func attachment(_ name: String, _ note: String, help: String, remove: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(name).font(.harness(size: 12)).foregroundStyle(FactoryDesign.rowText).lineLimit(1).truncationMode(.middle)
            Text(note).factoryCaption().lineLimit(1)
            Button("外す", action: remove).buttonStyle(.factoryLink(FactoryDesign.quiet)).help(help).accessibilityLabel(help)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 10)
    }

    /// The lines for the next video, one per row as 「名前: セリフ」; each name gets a voice of their own.
    private var scriptEditor: some View {
        let lines = VideoScript.parse(videoScript)
        let speakers = VideoScript.speakers(lines).filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 8) {
            Text("セリフ　" + (speakers.isEmpty ? "1行に「名前: セリフ」。名前ごとに別の声になります(男・夫・彼氏などの名前は男性の声)"
                 : "\(lines.count) 行・\(speakers.count) 人(\(speakers.joined(separator: "、")))")).factoryCaption()
            TextEditor(text: $videoScript)
                .font(.harness(size: 13)).foregroundStyle(FactoryDesign.text)
                .frame(minHeight: 54, maxHeight: 110)
                .scrollContentBackground(.hidden)
                .padding(6)
                .overlay { Rectangle().strokeBorder(FactoryDesign.glassLineStrong) }
                .accessibilityIdentifier(HarnessAccessibilityID.composerVideoScript)
        }
        .padding(.bottom, 14)
    }

    /// Photos library picks arrive as transferable items; each is read as image data and attached like a pasted image.
    func importPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photoItems = []
        Task {
            for (index, item) in items.enumerated() {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                store.importVisualImageData(data, displayName: "画像 \(index + 1)", source: .photoLibrary)
            }
        }
    }
}

/// Where the running job is spending its time; after it ends, how it went, until the next one begins.
private struct StageLine: View {
    var indicator: InferenceIndicator

    var body: some View {
        TimelineView(.periodic(from: .now, by: indicator.isActive ? 0.25 : 3600)) { context in
            let text = indicator.stages.summary(at: context.date)
            if !text.isEmpty {
                Text(text).factoryCaption().monospacedDigit().lineLimit(1).padding(.bottom, 6)
            }
        }
    }
}

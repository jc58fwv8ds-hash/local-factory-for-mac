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
    @FocusState private var fieldIsFocused: Bool
    /// Code mode's mode row: a plain conversation, or autopilot (the old
    /// 「おまかせで作る」 button, now the mock's Autopilot mode + 作る →).
    @State var autopilotSelected = false
    @AppStorage(VideoLength.settingKey) var videoSeconds = VideoLength.defaultSeconds
    @AppStorage(VideoSpeech.settingKey) var videoSpeech = VideoSpeech.auto
    @AppStorage(VideoSpeech.scriptKey) private var videoScript = ""

    var instructionIsEmpty: Bool {
        store.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            VisualAttachmentStrip(session: store.visualAttachments) {
                store.removeVisualAttachment($0)
            }
            if !store.documentAttachments.isEmpty { documentStrip }
            if let voice = store.attachedVoice { voiceChip(voice) }
            if store.workspaceMode == .chat, store.composerPurpose == .video, videoSpeech == .script, store.attachedVoice == nil {
                scriptEditor
            }
            if let folder = store.attachedFolder {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                    Text(folder.lastPathComponent).font(.harness(.caption, weight: .medium))
                    Text("「名前を連番にして」のように頼めます").font(.harness(.caption2)).foregroundStyle(.secondary)
                    Button { store.attachedFolder = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .help("フォルダの添付をやめる")
                }
                .padding(.horizontal, 30)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if store.voiceConversation.showsStatus {
                VoiceConversationStatus(store: store)
            } else if store.voiceCapture.showsStatus {
                VoiceTranscriptStatus(store: store)
            }

            // Mock Screen 01 composer: mode row, hairline input with a boxed
            // 作る →, attachment links underneath. No card, no chip row.
            VStack(alignment: .leading, spacing: 0) {
                modesRow
                    .padding(.bottom, 14)
                if store.isGenerating {
                    HStack(spacing: 8) {
                        Text(store.generationStatusMessage)
                            .font(.harness(.caption2))
                            .foregroundStyle(.secondary)
                        if let start = store.generationStartedAt { RemainingTimeLabel(kind: store.generationJobKind, startedAt: start) }
                    }
                    .padding(.bottom, 6)
                }
                StageLine(indicator: .shared)
                HStack(alignment: .center, spacing: 18) {
                    TextField(
                        store.workspaceMode == .chat ? "メッセージを入力" : "作りたいもの、直したいことを書く",
                        text: $store.instruction,
                        axis: .vertical
                    )
                    .textFieldStyle(.plain)
                    .font(.harness(size: 13.5, weight: .light))
                    .focused($fieldIsFocused)
                    .accessibilityIdentifier(HarnessAccessibilityID.commandField)
                    .lineLimit(1...6)
                    .disabled(store.isGenerating)
                    .onSubmit { submit() }
                    submitButton
                }
                .contentShape(Rectangle())
                .onTapGesture { fieldIsFocused = true }
                attachRow
                    .padding(.top, 12)
            }
            .padding(.horizontal, 30)
            .padding(.top, 18)
            .padding(.bottom, 22)
        }
        .background(Color.black)
        .overlay(alignment: .top) { Rectangle().fill(FactoryDesign.hairline).frame(height: 1) }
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
        .alert("確認", isPresented: Binding(get: { store.pendingConsent != nil }, set: { if !$0 { store.pendingConsent = nil } }),
               presenting: store.pendingConsent) { pending in
            Button("続ける") { store.consentGiven(pending) }
            Button("やめる", role: .cancel) { store.pendingConsent = nil }
        } message: { pending in
            Text(pending.reason)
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


    /// The lines for the next video, one per row as 「名前: セリフ」; each name gets a voice of their own.
    private var scriptEditor: some View {
        let lines = VideoScript.parse(videoScript)
        let speakers = VideoScript.speakers(lines).filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble")
                Text("セリフ").font(.harness(.caption, weight: .medium))
                Text(speakers.isEmpty ? "1行に「名前: セリフ」。名前ごとに別の声になります(男・夫・彼氏などの名前は男性の声)"
                     : "\(lines.count) 行・\(speakers.count) 人(\(speakers.joined(separator: "、")))")
                    .font(.harness(.caption2)).foregroundStyle(.secondary)
            }
            TextEditor(text: $videoScript)
                .font(.harness(.body))
                .frame(minHeight: 54, maxHeight: 110)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(.quaternary.opacity(0.4), in: Rectangle())
                .accessibilityIdentifier(HarnessAccessibilityID.composerVideoScript)
        }
        .padding(.horizontal, 30)
        .padding(.top, 8)
    }

    /// The attached voice file: its name and length; the next video's mouth moves to it.
    private func voiceChip(_ voice: AttachedVoice) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "waveform")
            Text(voice.name).font(.harness(.caption, weight: .medium)).lineLimit(1).truncationMode(.middle)
            if let seconds = voice.seconds { Text("\(Int(seconds.rounded())) 秒").font(.harness(.caption2)).foregroundStyle(.secondary) }
            Text("次の動画のセリフになります(口の動きを合わせます)").font(.harness(.caption2)).foregroundStyle(.secondary)
            Button { store.removeVoice() } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless)
                .help("音声ファイルの添付をやめる")
        }
        .padding(.horizontal, 30)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Attached documents as small chips: name, what was read, and a remove button.
    private var documentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.documentAttachments) { document in
                    HStack(spacing: 6) {
                        Image(systemName: document.kind == "PDF" ? "doc.richtext" : document.kind == "Excel" ? "tablecells" : "doc.text")
                        VStack(alignment: .leading, spacing: 0) {
                            Text(document.displayName).font(.harness(.caption, weight: .medium)).lineLimit(1)
                            Text("\(document.kind)・\(document.summary)").font(.harness(.caption2)).foregroundStyle(.secondary)
                        }
                        Button { store.removeDocument(document.id) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                            .help("添付をやめる")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.05), in: Rectangle())
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 10)
        }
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
                Text(text)
                    .font(.harness(.caption2))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }
}

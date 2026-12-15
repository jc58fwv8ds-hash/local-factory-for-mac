import PhotosUI
import HarnessCore
import SwiftUI

extension CommandComposer {
    // MARK: - Mock composer pieces

    var autopilotAvailable: Bool {
        store.workspaceMode == .code && store.library.selectedRecord?.sourceLocation != nil
    }

    func submit() {
        if store.isGenerating {
            store.stopGeneration()
        } else if autopilotSelected, autopilotAvailable,
                  let record = store.library.selectedRecord {
            AutopilotRequests.shared.request(store.instruction, projectID: record.id)
            store.instruction = ""
        } else {
            store.submitInstruction()
        }
    }

    var submitTitle: String {
        if store.isGenerating { return "止める ■" }
        if store.workspaceMode == .chat, store.composerPurpose == .conversation { return "送る →" }
        return "作る →"
    }

    var submitButton: some View {
        Button(action: submit) {
            Text(submitTitle)
                .font(.harness(size: 11, weight: .light)).tracking(2.6)
                .foregroundStyle(instructionIsEmpty && !store.isGenerating ? FactoryDesign.muted : Color.white)
                .padding(.horizontal, 22).padding(.vertical, 11)
                .overlay(Rectangle().stroke(Color(white: 0.29)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverGrainShake()
        .disabled(!store.isGenerating && (instructionIsEmpty || store.visualAttachments.isImporting))
        .help(store.isGenerating ? "生成を停止" : autopilotSelected ? "計画から検証まで自動で進めます" : "AIへ送信")
        .accessibilityIdentifier(autopilotSelected && !store.isGenerating
                                 ? HarnessAccessibilityID.composerAutopilot
                                 : HarnessAccessibilityID.commandSubmit)
    }

    /// Conversation / Autopilot in code mode; Conversation / Image / Film in chat
    /// (the purposes that exist — Draft has no feature behind it, so it is not shown).
    @ViewBuilder var modesRow: some View {
        HStack(spacing: 26) {
            if store.workspaceMode == .code {
                modeButton("CONVERSATION", selected: !autopilotSelected) { autopilotSelected = false }
                if autopilotAvailable {
                    modeButton("AUTOPILOT", selected: autopilotSelected) { autopilotSelected = true }
                }
            } else {
                modeButton("CONVERSATION", selected: store.composerPurpose == .conversation) {
                    store.composerPurpose = .conversation
                }
                if store.availablePurposes.contains(.image) {
                    modeButton("IMAGE", selected: store.composerPurpose == .image) {
                        store.composerPurpose = .image
                    }
                }
                if store.availablePurposes.contains(.video) {
                    modeButton("FILM", selected: store.composerPurpose == .video) {
                        store.composerPurpose = .video
                    }
                }
                PurposeModelChip(purpose: store.composerPurpose, settings: store.purposeSettings)
            }
            Spacer(minLength: 0)
            VoiceConversationControl(store: store)
            VoiceInputControl(store: store)
        }
    }

    func modeButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.harness(size: 10.5, weight: .light)).tracking(3)
                .foregroundStyle(selected ? Color.white : Color(white: 0.44))
                .padding(.bottom, 5)
                .overlay(alignment: .bottom) {
                    if selected { Rectangle().fill(FactoryDesign.live).frame(height: 1) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverGrainShake()
    }

    var attachRow: some View {
        HStack(spacing: 24) {
            Menu {
                Button("写真ライブラリから選ぶ", systemImage: "photo.on.rectangle") {
                    isShowingPhotoLibrary = true
                }
                Button("画像ファイルを選ぶ", systemImage: "photo") {
                    isShowingImageImporter = true
                }
                Button("クリップボードから貼る", systemImage: "doc.on.clipboard") {
                    store.pasteVisualAttachment()
                }
                Divider()
                Button("文書を選ぶ(PDF・Word・Excel・CSV)", systemImage: "doc.text") {
                    isShowingDocumentImporter = true
                }
                Button("フォルダを選ぶ(名前の一括変更など)", systemImage: "folder") {
                    isShowingFolderImporter = true
                }
                Button("セリフの音声ファイルを選ぶ(動画の口を合わせる)", systemImage: "waveform") {
                    isShowingVoiceImporter = true
                }
            } label: {
                Text("添付ファイル")
                    .font(.harness(size: 11, weight: .light)).tracking(2.6)
                    .foregroundStyle(FactoryDesign.muted)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(store.isGenerating || store.visualAttachments.isImporting)
            .help("画像・文書・セリフの音声ファイルを添付")
            .accessibilityIdentifier(HarnessAccessibilityID.commandImageAdd)
            .photosPicker(isPresented: $isShowingPhotoLibrary, selection: $photoItems, maxSelectionCount: 4, matching: .images)
            .onChange(of: photoItems) { _, items in importPhotos(items) }

            HStack(spacing: 6) {
                ContinuityCameraButton { data, name in
                    store.importVisualImageData(data, displayName: name, source: .continuityCamera)
                }
                .frame(width: 20, height: 20)
                .disabled(store.isGenerating || store.visualAttachments.isImporting)
                Text("iPhone で撮影")
                    .font(.harness(size: 11, weight: .light)).tracking(2.6)
                    .foregroundStyle(FactoryDesign.muted)
            }

            if store.workspaceMode == .chat, store.composerPurpose == .video {
                Picker("長さ", selection: $videoSeconds) {
                    ForEach(VideoLength.choices, id: \.self) { Text("\($0) 秒").tag($0) }
                }
                .fixedSize()
                .font(.harness(.caption))
                .help("動画の長さ")
                Picker("セリフ", selection: $videoSpeech) {
                    ForEach(VideoSpeech.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .font(.harness(.caption))
                .disabled(store.attachedVoice != nil)
                .accessibilityIdentifier(HarnessAccessibilityID.composerVideoSpeech)
                Button { isShowingVoiceImporter = true } label: {
                    Text(store.attachedVoice == nil ? "音声を添付" : "音声あり")
                        .font(.harness(size: 11, weight: .light)).tracking(2.2)
                        .foregroundStyle(FactoryDesign.muted)
                }
                .buttonStyle(.plain)
                .disabled(store.isGenerating)
            }
            Spacer(minLength: 0)
        }
    }

}

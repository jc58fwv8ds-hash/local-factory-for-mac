import PhotosUI
import HarnessCore
import SwiftUI

extension CommandComposer {
    var autopilotAvailable: Bool {
        store.workspaceMode == .code && store.library.selectedRecord?.sourceLocation != nil
    }

    func submit() {
        if store.isGenerating {
            store.stopGeneration()
        } else if instructionIsEmpty {
            fieldIsFocused = true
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
        Button(submitTitle, action: submit)
            .buttonStyle(.factoryMain)
            .disabled(!store.isGenerating && store.visualAttachments.isImporting)
            .help(store.isGenerating ? "生成を停止" : autopilotSelected ? "計画から検証まで自動で進めます" : "AIへ送信")
            .accessibilityIdentifier(autopilotSelected && !store.isGenerating
                                     ? HarnessAccessibilityID.composerAutopilot
                                     : HarnessAccessibilityID.commandSubmit)
    }

    /// The mock's row, selected in white with a blue line. Its Draft is not here: writing left the menu on 2026-11-07
    /// (WorkspaceStore+Mode), a conversation writes too.
    var modesRow: some View {
        HStack(spacing: 26) {
            if store.workspaceMode == .code {
                modeButton("CONVERSATION", selected: !autopilotSelected || !autopilotAvailable) { autopilotSelected = false }
                modeButton("AUTOPILOT", selected: autopilotSelected && autopilotAvailable) { autopilotSelected = true }
                    .disabled(!autopilotAvailable)
                    .help(autopilotAvailable ? "計画から検証まで自動で進めます" : "ソースのフォルダを読み込んだプロジェクトで使えます")
                modeButton("IMAGE / FILM", selected: false) { store.selectedSection = .images }
            } else {
                modeButton("CONVERSATION", selected: store.composerPurpose == .conversation) {
                    store.composerPurpose = .conversation
                }
                if store.availablePurposes.contains(.image) || store.availablePurposes.contains(.video) {
                    modeButton("IMAGE / FILM", selected: isGenerationPurpose) {
                        if !isGenerationPurpose { store.composerPurpose = store.availablePurposes.contains(.image) ? .image : .video }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var isGenerationPurpose: Bool { store.composerPurpose == .image || store.composerPurpose == .video }

    private func modeButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.harness(size: 10.5)) }
            .buttonStyle(.factoryMode(isSelected: selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var attachRow: some View {
        HStack(spacing: 24) {
            Menu {
                Button("写真ライブラリから選ぶ") {
                    isShowingPhotoLibrary = true
                }
                Button("画像ファイルを選ぶ") {
                    isShowingImageImporter = true
                }
                Button("クリップボードから貼る") {
                    store.pasteVisualAttachment()
                }
                Divider()
                Button("文書を選ぶ(PDF・Word・Excel・CSV)") {
                    isShowingDocumentImporter = true
                }
                Button("フォルダを選ぶ(名前の一括変更など)") {
                    isShowingFolderImporter = true
                }
                Button("セリフの音声ファイルを選ぶ(動画の口を合わせる)") {
                    isShowingVoiceImporter = true
                }
            } label: {
                Text("添付ファイル")
            }
            .menuStyle(.button).menuIndicator(.hidden)
            .fixedSize()
            .disabled(store.isGenerating || store.visualAttachments.isImporting)
            .help("画像・文書・セリフの音声ファイルを添付")
            .accessibilityIdentifier(HarnessAccessibilityID.commandImageAdd)
            .photosPicker(isPresented: $isShowingPhotoLibrary, selection: $photoItems, maxSelectionCount: 4, matching: .images)
            .onChange(of: photoItems) { _, items in importPhotos(items) }

            ContinuityCameraButton { data, name in
                store.importVisualImageData(data, displayName: name, source: .continuityCamera)
            }
            .fixedSize()
            .disabled(store.isGenerating || store.visualAttachments.isImporting)

            if store.workspaceMode == .chat, isGenerationPurpose {
                HStack(spacing: 14) {
                    attachToggle("画像", selected: store.composerPurpose == .image) { store.composerPurpose = .image }
                    if store.availablePurposes.contains(.video) {
                        attachToggle("動画", selected: store.composerPurpose == .video) { store.composerPurpose = .video }
                    }
                }
            }

            VoiceConversationControl(store: store)
            VoiceInputControl(store: store)

            if store.workspaceMode == .chat, store.composerPurpose == .video {
                FactoryChoice(label: "動画の長さ", options: VideoLength.choices.map { ($0, "\($0) 秒") },
                              selection: $videoSeconds, color: FactoryDesign.dim)
                FactoryChoice(label: "セリフ", options: VideoSpeech.allCases.map { ($0, $0.title) },
                              selection: $videoSpeech, color: FactoryDesign.dim)
                    .disabled(store.attachedVoice != nil)
                    .accessibilityIdentifier(HarnessAccessibilityID.composerVideoSpeech)
                Button(store.attachedVoice == nil ? "音声を添付" : "音声あり") { isShowingVoiceImporter = true }
                    .disabled(store.isGenerating)
            }
            Spacer(minLength: 0)
            if store.workspaceMode == .chat {
                PurposeModelChip(purpose: store.composerPurpose, settings: store.purposeSettings)
            } else {
                attachToggle("詳細", selected: isInspectorVisible) { isInspectorVisible.toggle() }
            }
        }
        .buttonStyle(.factoryLink(FactoryDesign.dim, tracking: 2.8))
        .padding(.leading, -2).padding(.vertical, -6)
    }

    private func attachToggle(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.factoryLink(selected ? .white : FactoryDesign.dim, tracking: 2.8))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

import HarnessCore
import SwiftUI

struct VoiceCapsuleCard: View {
    @Bindable var store: WorkspaceStore
    let manifest: VoiceCapsuleManifest
    @State private var isConfirmingDeletion = false
    @State private var isShowingTranscriptEditor = false

    private var reference: VoiceReferenceDescriptor? { manifest.references.first }

    var body: some View {
        VoiceRow(name: manifest.displayName, lines: [reference.map(sampleDetail), capsuleStatus].compactMap { $0 }) {
            if reference?.transcriptContentHash == nil {
                Button("文字起こしを追加") { isShowingTranscriptEditor = true }
                    .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleTranscriptAdd)
            }
            Button("削除") { isConfirmingDeletion = true }.buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
        .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsule(manifest.id))
        .confirmationDialog(
            "\(manifest.displayName)を削除しますか？",
            isPresented: $isConfirmingDeletion,
            titleVisibility: .visible
        ) {
            Button("声モデルと見本音声を削除", role: .destructive) {
                Task { await store.removeVoiceCapsule(manifest) }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("端末内に保存したVoice Capsuleを削除します。元のMP3は変更しません。")
        }
        .sheet(isPresented: $isShowingTranscriptEditor) {
            VoiceCapsuleTranscriptView(
                store: store,
                manifest: manifest,
                isPresented: $isShowingTranscriptEditor
            )
        }
    }

    private func sampleDetail(_ reference: VoiceReferenceDescriptor) -> String {
        let seconds = Double(reference.durationMilliseconds) / 1_000
        let transcript = reference.transcriptContentHash == nil ? "文字起こしなし" : "文字起こしあり"
        return String(format: "%.1f秒・%@・端末外へ共有しない", seconds, transcript)
    }

    private var capsuleStatus: String {
        guard reference?.transcriptContentHash != nil else {
            return "正確な文字起こしを追加すると利用可能"
        }
        return store.voiceEngine.readiness.canSynthesize
            ? "実音声テスト後に選択可能"
            : "Qwen3-TTSの準備が必要"
    }
}

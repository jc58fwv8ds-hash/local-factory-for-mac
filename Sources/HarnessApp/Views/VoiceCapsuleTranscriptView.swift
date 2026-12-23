import HarnessCore
import SwiftUI

struct VoiceCapsuleTranscriptView: View {
    @Bindable var store: WorkspaceStore
    let manifest: VoiceCapsuleManifest
    @Binding var isPresented: Bool
    @State private var transcript = ""
    @State private var errorMessage: String?
    @State private var isSaving = false

    private var canSave: Bool {
        !isSaving
            && VoiceCapsuleTranscriptPolicy.validationError(
                for: transcript,
                allowsEmpty: false
            ) == nil
    }

    var body: some View {
        FactorySheet(eyebrow: "Voices — Transcript", title: "文字起こしを追加", sub: manifest.displayName, onClose: { isPresented = false }) {
            FactoryEntry(label: "Words — 話している言葉", isLast: true, spacing: 12) {
                Text("見本音声で実際に話している言葉を、助詞や言いよどみも含めてそのまま入力してください。内容はこのMacだけに保存します。").factoryBody(dim: true)
                FactoryField(prompt: "例：今日は新しいアイデアについて話します。", text: $transcript, lineLimit: 3...10)
                    .padding(.vertical, 12).factoryLine(.bottom, FactoryDesign.glassLineStrong)
                    .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleTranscriptAddField)
                FactoryCount(count: transcript.count, limit: VoiceCapsuleTranscriptPolicy.maximumCharacters)
                Text("一度追加した内容は、まだ編集できません。").factoryCaption()
                if let errorMessage { FactoryAttention(title: "追加できませんでした", lines: [errorMessage], isFailure: true) }
            }
        } footer: {
            Text("見本音声と元のMP3は変更しません").factoryCaption()
            Spacer(minLength: 0)
            Button(isSaving ? "保存しています" : "追加") { save() }.buttonStyle(.factoryMain)
                .disabled(!canSave)
                .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleTranscriptAddSave)
        }
        .frame(width: 620, height: 480)
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        Task {
            let saved = await store.addTranscript(transcript, to: manifest)
            isSaving = false
            if saved {
                isPresented = false
            } else {
                errorMessage = store.voiceCapsules.lastErrorMessage
                    ?? "文字起こしを追加できませんでした。"
            }
        }
    }
}

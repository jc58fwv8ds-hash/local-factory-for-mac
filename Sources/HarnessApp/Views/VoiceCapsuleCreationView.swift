import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

struct VoiceCapsuleCreationView: View {
    @Bindable var store: WorkspaceStore
    @Binding var isPresented: Bool
    @State private var isShowingImporter = false
    @State private var selectedURL: URL?
    @State private var inspection: VoiceSampleInspection?
    @State private var displayName = ""
    @State private var transcript = ""
    @State private var confirmsRights = false
    @State private var errorMessage: String?
    @State private var isWorking = false

    private var canCreate: Bool {
        selectedURL != nil
            && inspection != nil
            && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && displayName.count <= 80
            && transcript.count <= VoiceCapsuleTranscriptPolicy.maximumCharacters
            && confirmsRights
            && !isWorking
    }

    var body: some View {
        FactorySheet(eyebrow: "Voices — Own voice", title: "声モデルを作る", sub: "見本音声をこのMacの中だけに保存します", onClose: { isPresented = false }) {
            sourceSection
            nameSection
            transcriptSection
            consentSection
            if let errorMessage {
                FactoryAttention(title: "うまくいきませんでした", lines: [errorMessage], isFailure: true).padding(.vertical, 18)
            }
        } footer: {
            Text("元のMP3は変更しません").factoryCaption()
            Spacer(minLength: 0)
            Button(isWorking ? "作っています" : "作る") { create() }.buttonStyle(.factoryMain)
                .disabled(!canCreate)
                .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleCreate)
        }
        .frame(width: 650, height: 700)
        .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleCreator)
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.mp3]
        ) { result in
            if case .success(let url) = result { inspect(url) }
        }
    }

    private var sourceSection: some View {
        FactoryEntry(label: "01 — 声の見本", spacing: 10) {
            Text("話し声がはっきりした3〜30秒、50MB以内のMP3を使ってください。保存するときに24kHz・モノラルへ整えます。").factoryBody(dim: true)
            if isWorking && inspection == nil {
                FactoryProgress(text: "音声を確認しています")
            } else if let inspection {
                FactoryIndexLine(title: inspection.displayName,
                                 state: "\(inspection.durationLabel) ／ \(inspection.channelCount)ch ／ \(Int(inspection.sampleRate))Hz", stateWidth: 200)
            }
            FactoryLinks {
                Button(selectedURL == nil ? "MP3を選ぶ" : "別のMP3を選ぶ") { isShowingImporter = true }
                    .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleChooseMP3)
            }
        }
    }

    private var nameSection: some View {
        FactoryEntry(label: "02 — 声の名前", spacing: 8) {
            FactoryLineField(prompt: "例：自分の声", text: $displayName) { FactoryCount(count: displayName.count, limit: 80) }
                .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleName)
        }
    }

    private var transcriptSection: some View {
        FactoryEntry(label: "03 — 見本音声の文字起こし（任意）", spacing: 8) {
            FactoryField(prompt: "話している内容をできるだけ正確に", text: $transcript, lineLimit: 1...5)
                .padding(.vertical, 10).factoryLine(.bottom, FactoryDesign.glassLineStrong)
                .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleTranscript)
            Text("保存だけなら空欄でも構いません。Qwen3-TTSで声を再現するときは、正確な文字起こしが必要です。").factoryCaption()
        }
    }

    private var consentSection: some View {
        FactoryEntry(label: "04 — 使う権利", isLast: true, spacing: 8) {
            Toggle("私は本人、またはこの声を使う許可を受けた権利者です", isOn: $confirmsRights)
                .accessibilityIdentifier(HarnessAccessibilityID.voiceCapsuleConsent)
            Text("Local Factoryは権利を取得しません。声モデルはこのMacだけに保存し、合成音声であることを表示します。外部への共有は、話者の確認が整うまで使えません。").factoryCaption()
        }
    }

    private func inspect(_ url: URL) {
        selectedURL = url
        inspection = nil
        errorMessage = nil
        displayName = url.deletingPathExtension().lastPathComponent
        isWorking = true
        Task {
            do {
                inspection = try await store.voiceCapsules.inspectMP3(at: url)
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }

    private func create() {
        guard let selectedURL else { return }
        isWorking = true
        errorMessage = nil
        Task {
            let created = await store.createVoiceCapsule(
                from: selectedURL,
                displayName: displayName,
                transcript: transcript,
                confirmsRights: confirmsRights
            )
            isWorking = false
            if created {
                isPresented = false
            } else {
                errorMessage = store.voiceCapsules.lastErrorMessage
                    ?? "声モデルを作れませんでした。"
            }
        }
    }
}

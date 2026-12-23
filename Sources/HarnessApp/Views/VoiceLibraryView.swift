import HarnessCore
import SwiftUI

struct VoiceLibraryView: View {
    @Bindable var store: WorkspaceStore
    @State private var isShowingAddVoice = false
    @State private var isShowingVoiceCapsuleCreator = false

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Voices — Library", title: "声", sub: Text("いまの声　\(store.voiceLibrary.selectedProfile.displayName)")) {
                Menu("声を追加") {
                    Button("MP3から声モデルを作る") { isShowingVoiceCapsuleCreator = true }
                    Button("Macの声を追加") {
                        store.voiceLibrary.refresh()
                        isShowingAddVoice = true
                    }
                }
                .menuStyle(.button).buttonStyle(.factoryLink).menuIndicator(.hidden).fixedSize()
                .accessibilityIdentifier(HarnessAccessibilityID.voiceAdd)
            }
            section("Included — 標準の声", profiles(.includedPreset))
            if !store.voiceCapsules.manifests.isEmpty {
                FactoryEntry(label: "Own voice — 自分の声モデル", note: "音声と設定はこのMacだけに保存します") {
                    ForEach(store.voiceCapsules.manifests) { VoiceCapsuleCard(store: store, manifest: $0) }
                }
            }
            section("Added — 追加した声", profiles(.systemVoice))
            VoiceEngineStatusCard(store: store.voiceEngine)
            if store.voiceEngine.readiness.canSynthesize {
                VoiceEngineBenchmarkCard(engineStore: store.voiceEngine, capsules: store.voiceCapsules.manifests)
            }
        }
        .accessibilityIdentifier(HarnessAccessibilityID.voiceLibrary)
        .sheet(isPresented: $isShowingAddVoice) {
            AddSystemVoiceView(store: store, isPresented: $isShowingAddVoice)
        }
        .sheet(isPresented: $isShowingVoiceCapsuleCreator) {
            VoiceCapsuleCreationView(
                store: store,
                isPresented: $isShowingVoiceCapsuleCreator
            )
        }
        .onDisappear { store.voiceLibrary.preview.stop() }
    }

    private func profiles(_ source: VoiceModelSource) -> [VoiceModelProfile] {
        store.voiceLibrary.profiles.filter { $0.source == source }
    }

    @ViewBuilder
    private func section(_ label: String, _ profiles: [VoiceModelProfile]) -> some View {
        if !profiles.isEmpty {
            FactoryEntry(label: label) {
                ForEach(profiles) { VoiceProfileCard(store: store, profile: $0) }
            }
        }
    }
}

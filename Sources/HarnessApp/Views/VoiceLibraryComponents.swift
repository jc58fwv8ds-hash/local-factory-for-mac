import HarnessCore
import SwiftUI

/// A voice, one row: name and what it is for, then hear it and use it.
struct VoiceProfileCard: View {
    @Bindable var store: WorkspaceStore
    let profile: VoiceModelProfile

    private var isSelected: Bool { store.voiceLibrary.selectedProfileID == profile.id }

    private var isPlaying: Bool { store.voiceLibrary.preview.playingProfileID == profile.id }

    var body: some View {
        VoiceRow(name: profile.displayName, isSelected: isSelected,
                 lines: [profile.summary, profile.source == .includedPreset ? nil : profile.languageCode].compactMap { $0 }) {
            Button(isPlaying ? "停止" : "試聴") { store.voiceLibrary.preview.toggle(profile) }
            if isSelected {
                Text("使用中").font(.harness(size: 11)).tracking(2.4).foregroundStyle(FactoryDesign.muted)
            } else {
                Button("この声を使う") { store.selectVoiceModel(profile) }
                if profile.isRemovable {
                    Button("外す") { store.removeVoiceModel(profile) }.buttonStyle(.factoryLink(FactoryDesign.quiet))
                }
            }
        }
        .accessibilityIdentifier(HarnessAccessibilityID.voiceProfile(profile.id))
    }
}

struct VoiceRow<Links: View>: View {
    let name: String
    var isSelected = false
    let lines: [String]
    @ViewBuilder let links: Links

    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.harness(size: 13.5)).tracking(0.5)
                    .foregroundStyle(isSelected ? .white : FactoryDesign.action)
                ForEach(lines, id: \.self) { Text($0).factoryCaption() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 18) { links }.padding(.top, -4)
        }
        .padding(.vertical, 12)
        .rowHover()
        .overlay(alignment: .leading) { if isSelected { Rectangle().fill(.white).frame(width: 1).offset(x: -14) } }
        .factoryLine(.bottom)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct AddSystemVoiceView: View {
    @Bindable var store: WorkspaceStore
    @Binding var isPresented: Bool
    @State private var search = ""

    private var filteredVoices: [SystemVoiceOption] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.voiceLibrary.availableToAdd }
        return store.voiceLibrary.availableToAdd.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.languageCode.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Voices — Add", title: "Macの声を追加", sub: Text("Macにある音声への参照だけを保存します")) {
                Button("閉じる") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(HarnessAccessibilityID.voiceDone)
            }
            FactoryField(prompt: "声の名前または言語を検索", text: $search)
                .padding(.vertical, 18).factoryLine(.bottom, FactoryDesign.glassLineStrong)
            if filteredVoices.isEmpty {
                Text(search.isEmpty ? "使える音声はすべて追加してあります。" : "一致する声がありません。検索する言葉を変えてみてください。")
                    .factoryBody(dim: true).padding(.vertical, 26)
            }
            ForEach(filteredVoices) { voice in
                let profile = VoiceModelCatalog.systemProfile(identifier: voice.id, name: voice.name, languageCode: voice.languageCode)
                VoiceRow(name: voice.name, lines: ["\(voice.languageCode) ／ \(voice.qualityLabel)"]) {
                    Button(store.voiceLibrary.preview.playingProfileID == profile.id ? "停止" : "試聴") {
                        store.voiceLibrary.preview.toggle(profile)
                    }
                    Button("追加") { if store.addSystemVoice(voice) { isPresented = false } }
                }
            }
        }
        .frame(width: 620, height: 590)
        .factoryWindow()
        .onDisappear { store.voiceLibrary.preview.stop() }
    }
}

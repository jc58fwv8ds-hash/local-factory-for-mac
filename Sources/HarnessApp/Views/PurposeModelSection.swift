import HarnessCore
import SwiftUI

/// 「用途ごとのモデル」 in the model settings (2026-10-09): for 文章を書く and 画像を作る, the project's model (default) or an
/// option from the local catalog file. Nothing changes until the user picks something here.
struct PurposeModelSection: View {
    @State private var settings = PurposeModelSettings()
    @State private var chosen: [ModelPurpose: String] = [:]

    var body: some View {
        FactoryEntry(label: "By purpose — 用途ごとのモデル", spacing: 14) {
            Text("チャットの会話と、画像・動画の制作で使うモデルです。印の付いたモデルは安全のための制限が少ないものです。コードのモードでは使いません。")
                .factoryBody(dim: true)
            if settings.catalog == .empty {
                Text("追加のモデルの一覧（purpose-models.json）がありません。").factoryCaption()
            } else {
                ForEach(ModelPurpose.allCases.filter { $0 != .writing && (($0 != .video && $0 != .conversation) || !settings.catalog.options(for: $0).isEmpty) },
                        id: \.self) { purpose in
                    picker(purpose)
                }
            }
        }
        .onAppear {
            for purpose in ModelPurpose.allCases { chosen[purpose] = settings.chosen(purpose)?.id ?? "" }
        }
    }

    private func picker(_ purpose: ModelPurpose) -> some View {
        let options = settings.catalog.options(for: purpose)
        let binding = Binding<String>(get: { chosen[purpose] ?? "" }, set: { id in
            chosen[purpose] = id
            settings.choose(id.isEmpty ? nil : id, for: purpose)
        })
        let none = purpose == .writing || purpose == .conversation ? "プロジェクトのモデル（既定）" : "選ばない"
        // A menu item shows text only: the mark goes in front of the name.
        let choices = [(value: "", name: none)] + options.map { (value: $0.id, name: ($0.badge.map { "【\($0)】" } ?? "") + $0.label) }
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Text(purpose.title).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                Spacer(minLength: 0)
                FactoryChoice(label: purpose.title, options: choices, selection: binding)
            }
            if let note = options.first(where: { $0.id == chosen[purpose] })?.note { Text(note).factoryCaption() }
        }
        .padding(.bottom, 8)
        .factoryLine(.bottom)
    }
}

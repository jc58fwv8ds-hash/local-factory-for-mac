import HarnessCore
import SwiftUI

/// Every picture the App made: each original with what was made from it, hanging from a thin line (mock Screen 02).
struct ImagesView: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    @State private var text = ""
    @State private var model = ""
    @AppStorage(ImageSize.settingKey) private var size = ImageSize.defaultSize

    private var settings: PurposeModelSettings { store.purposeSettings }
    private var hasModel: Bool { !settings.catalog.options(for: .image).isEmpty }
    private var groups: [WorkGroup] { works.shownGroups(isVideo: false) }

    var body: some View {
        VStack(spacing: 0) {
            FactoryScreen {
                FactoryHead(eyebrow: "Images — Generation & Works", title: "Images",
                            sub: ["生成と加工", modelName].compactMap { $0 }.joined(separator: " ／ "))
                FactoryGenerationBar(prompt: "描きたいものを書く", text: $text, button: "作る →", isEnabled: hasModel && !works.isBusy(store)) {
                    if works.make(text, isVideo: false, in: store) { text = "" }
                } options: {
                    if hasModel { WorkModelChoice(purpose: .image, settings: settings, chosen: $model) }
                    FactoryChoice(label: "サイズ", options: ImageSize.choices.map { ($0, $0) }, selection: $size)
                }
                note
                ForEach(groups) { group in
                    WorkGroupRow(store: store, works: works, group: group)
                }
                if groups.isEmpty {
                    Text(works.works(isVideo: false).isEmpty ? "作った画像はまだありません。上に描きたいものを書くと、ここに並びます。" : "ここに入る画像はありません。")
                        .factoryBody(dim: true).padding(.vertical, 26)
                }
            }
            WorkBatchBar(store: store, works: works, isVideo: false)
        }
        .onAppear {
            model = settings.chosen(.image)?.id ?? ""
            selectFirst()
        }
        .onChange(of: works.images.map(\.id)) { selectFirst() }
    }

    private var modelName: String? {
        settings.catalog.options(for: .image).first { $0.id == model }.map { WorkCatalog.shortModel($0.label) }
    }

    @ViewBuilder private var note: some View {
        if !hasModel {
            Text("画像を作るモデルが見つかりません。左の MODELS で確かめてください。").factoryCaption().padding(.top, 10)
        } else if works.isBusy(store) {
            Text("生成は一度に一つです。今の生成が終わると、次を作れます。").factoryCaption().padding(.top, 10)
        }
    }

    /// The newest one, so that what can be done with a work is in view.
    private func selectFirst() {
        if works.work(works.selectedID)?.isVideo != false { works.selectedID = groups.first?.id }
    }
}

private struct WorkGroupRow: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    let group: WorkGroup

    private var selected: Work? { group.all.first { $0.id == works.selectedID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                WorkTile(work: group.original, works: works, width: 172)
                if !group.derived.isEmpty || group.original.state != .ready {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(label.uppercased()).factoryLabel(tracking: 2.9)
                        if case .running(let step) = group.original.state, let change = store.imageChanges[group.id] {
                            JobProgress(step: step, kind: change.jobKind, startedAt: change.startedAt, output: change.output)
                                .frame(maxWidth: 420, alignment: .leading)
                        }
                        if case .failed(let message) = group.original.state {
                            FactoryAttention(title: "生成できませんでした", lines: [message], isFailure: true)
                        }
                        if !group.derived.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 106, maximum: 106), spacing: 14, alignment: .top)],
                                      alignment: .leading, spacing: 14) {
                                ForEach(group.derived) { WorkTile(work: $0, works: works, width: 106, isDerived: true) }
                            }
                        }
                        if group.original.state != .ready {
                            WorkActions(store: store, works: works, work: group.original).padding(.leading, -2)
                        }
                    }
                    .padding(.leading, 18)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .overlay(alignment: .leading) { Rectangle().fill(FactoryDesign.tileLine).frame(width: 1) }
                    .padding(.top, 4)
                }
            }
            if let selected, selected.state == .ready || selected.id != group.id {
                WorkActions(store: store, works: works, work: selected).padding(.leading, -2).padding(.top, 14)
                if selected.state == .ready {
                    WorkInstruction(store: store, works: works, work: selected)
                        .padding(.top, 16)
                        .factoryLine(.top, FactoryDesign.glassLineMedium)
                        .padding(.top, 10)
                }
            }
        }
        .padding(.top, 20).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryLine(.bottom)
    }

    private var label: String {
        switch group.original.state {
        case .ready: "派生 — Derived"
        case .missing: "状態 — 元ファイルなし"
        case .running: "状態 — 生成中"
        case .failed: "状態 — 失敗"
        case .stopped: "状態 — 中止"
        }
    }
}

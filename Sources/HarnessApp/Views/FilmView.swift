import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

/// Every video the App made, one row each; what was made from another one is set in below it (mock Screen 03).
struct FilmView: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    @State private var text = ""
    @State private var model = ""
    @State private var isChoosingPicture = false
    @AppStorage(VideoLength.settingKey) private var seconds = VideoLength.defaultSeconds

    private var settings: PurposeModelSettings { store.purposeSettings }
    private var hasModel: Bool { !settings.catalog.options(for: .video).isEmpty }
    private var groups: [WorkGroup] { works.shownGroups(isVideo: true) }

    var body: some View {
        VStack(spacing: 0) {
            FactoryScreen {
                FactoryHead(eyebrow: "Film — Generation & Works", title: "Film",
                            sub: Text(["生成と仕上げ", modelName].compactMap { $0 }.joined(separator: " ／ "))) {
                    Button("学習") { store.selectedSection = .training }
                        .buttonStyle(.factoryLink(FactoryDesign.dim))
                        .help("人物の顔と動きの学習")
                        .accessibilityIdentifier(HarnessAccessibilityID.sidebarTraining)
                }
                FactoryGenerationBar(prompt: "動きにしたいもの、または元になる静止画", text: $text, button: "作る →",
                                     isEnabled: hasModel && !works.isBusy(store)) {
                    let source = works.works(isVideo: false).first { $0.file != nil && $0.file == works.filmPicture }
                    if works.make(text, isVideo: true, picture: works.filmPicture, from: source, in: store) {
                        text = ""
                        works.filmPicture = nil
                    }
                } options: {
                    if hasModel { WorkModelChoice(purpose: .video, settings: settings, chosen: $model) }
                    FactoryChoice(label: "長さ", options: VideoLength.choices.map { ($0, "\($0) 秒") }, selection: $seconds)
                    Button("元画像を選ぶ") { isChoosingPicture = true }
                }
                note
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups) { group in
                        row(group.original)
                        ForEach(group.derived) { row($0) }
                    }
                }
                .padding(.top, 22)
                if groups.isEmpty {
                    Text(works.works(isVideo: true).isEmpty ? "作った動画はまだありません。上に動きにしたいものを書くと、ここに並びます。" : "ここに入る動画はありません。")
                        .factoryBody(dim: true)
                }
            }
            WorkBatchBar(store: store, works: works, isVideo: true)
        }
        .fileImporter(isPresented: $isChoosingPicture, allowedContentTypes: [.png, .jpeg, .webP, .heic, .heif]) { result in
            if case .success(let file) = result { works.filmPicture = file }
        }
        .onAppear {
            model = settings.chosen(.video)?.id ?? ""
            if works.work(works.selectedID)?.isVideo != true { works.selectedID = groups.lazy.flatMap(\.all).first { $0.state == .ready }?.id }
        }
    }

    private var modelName: String? {
        settings.catalog.options(for: .video).first { $0.id == model }.map { WorkCatalog.shortModel($0.label) }
    }

    @ViewBuilder private var note: some View {
        if let picture = works.filmPicture {
            HStack(spacing: 14) {
                Text("元画像　\(picture.lastPathComponent)").factoryCaption().lineLimit(1).truncationMode(.middle)
                Button("外す") { works.filmPicture = nil }.buttonStyle(.factoryLink(FactoryDesign.quiet))
            }
            .padding(.top, 6)
        }
        if !hasModel {
            Text("動画を作るモデルが見つかりません。左の MODELS で確かめてください。").factoryCaption().padding(.top, 10)
        } else if works.isBusy(store) {
            Text("生成は一度に一つです。今の生成が終わると、次を作れます。").factoryCaption().padding(.top, 10)
        }
    }

    private func row(_ work: Work) -> some View { FilmRow(store: store, works: works, work: work) }
}

private struct FilmRow: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    let work: Work

    private var isDerived: Bool { work.parentID != nil && work.number.contains("-") }
    private var isMarked: Bool { works.marked.contains(work.id) }
    private var isSelected: Bool { works.selectedID == work.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 18) {
                if isDerived { Text("└").font(.harness(size: 13)).foregroundStyle(FactoryDesign.arrow).padding(.trailing, -10) }
                WorkPicture(work: work, facts: works.facts)
                    .frame(width: 148, height: 148 * 9 / 16)
                    .overlay { Rectangle().strokeBorder(isSelected || isMarked ? .white : FactoryDesign.tileLine, lineWidth: 1) }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 12) {
                        Text("\(work.number) \(work.title)\(isMarked ? " ✓" : "")").font(.harness(size: 13.5))
                            .foregroundStyle(isSelected ? .white : FactoryDesign.action).lineLimit(1)
                        if case .failed = work.state { Text("失敗").font(.harness(size: 11)).tracking(1.1).foregroundStyle(FactoryDesign.failed) }
                    }
                    state
                    WorkActions(store: store, works: works, work: work).padding(.leading, -2).padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 15)
            .contentShape(Rectangle())
            .rowHover()
            .onTapGesture(count: 2) { if work.state == .ready { works.openID = work.id } }
            .simultaneousGesture(TapGesture().onEnded {
                if NSEvent.modifierFlags.contains(.command) { works.toggleMark(work) } else { works.selectedID = work.id }
            })
            .factoryLine(.bottom)
            if isSelected, work.state == .ready {
                WorkInstruction(store: store, works: works, work: work)
                    .padding(.vertical, 12)
                    .factoryLine(.bottom)
                    .padding(.leading, 166)
            }
        }
        .padding(.leading, isDerived ? 64 : 0)
        .opacity(work.parentIsMissing ? 0.5 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var state: some View {
        switch work.state {
        case .running(let step):
            if let change = store.imageChanges[work.id] {
                JobProgress(step: step, kind: change.jobKind, startedAt: change.startedAt, output: change.output).frame(maxWidth: 420, alignment: .leading)
            }
        case .failed(let message):
            Text(message).factoryCaption().lineLimit(2)
        case .stopped: Text("止めました").factoryCaption()
        case .missing: Text("元ファイルなし ／ \(work.file?.lastPathComponent ?? "")").factoryCaption()
        case .ready:
            let facts = works.facts.facts(for: work.file)
            Text([derivation, facts?.secondsText, facts?.audioText, "完成"].compactMap { $0 }.joined(separator: " ／ ")).factoryCaption()
        }
    }

    private var derivation: String? {
        if let parent = works.work(work.parentID) { return "\(parent.number) の派生" }
        return works.work(work.sourceID).map { "静止画 \($0.number) から" }
    }
}

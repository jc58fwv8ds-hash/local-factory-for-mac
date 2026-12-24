import AppKit
import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

/// What can be done with one work, as a line of words. The mock also has Upscale and a voice for a finished video; the
/// App has nothing that does them, so they are not offered. Swap connects to 学習's existing face check (2026-12-24,
/// GUI parity C4/F4/H1: 「Swapは学習画面の既存FaceSwap機能を、完成した画像や動画の操作欄へ繋ぎ直してください」) — the
/// same `TrainingFaceCheck`/`FaceLock` that 学習 already uses, reached from here instead of only from there.
struct WorkActions: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    let work: Work
    var isColumn = false
    @State private var isDeleting = false
    @State private var isRelinking = false
    @State private var isSwapping = false
    private var faceCheck: TrainingFaceCheck { .shared }

    var body: some View {
        let layout = isColumn ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 22))
        VStack(alignment: .leading, spacing: 8) {
            layout { links }
            if faceCheck.isRunning, faceCheck.video == work.file {
                Text("顔を入れ替えています" + (faceCheck.progress.map { "（\($0)）" } ?? "")).factoryCaption()
            } else if let result = faceCheck.result, faceCheck.video == nil, faceCheck.lastSwapped == work.file {
                Text(result).factoryCaption()
            }
        }
            .confirmationDialog("「\(work.number) \(work.title)」を削除しますか？", isPresented: $isDeleting) {
                Button("削除", role: .destructive) { works.delete([work], in: store) }
                Button("やめる", role: .cancel) {}
            } message: { Text("ファイルは Mac のゴミ箱へ移り、会話からも外れます。ファイルはゴミ箱から戻せます。") }
            .fileImporter(isPresented: $isRelinking, allowedContentTypes: work.isVideo ? [.movie] : [.image]) { result in
                if case .success(let file) = result { works.relink(work, to: file, in: store) }
            }
            .alert("顔を入れ替えて作る", isPresented: $isSwapping) {
                Button("顔の画像を選ぶ") { chooseFace() }
                Button("やめる", role: .cancel) {}
            } message: {
                Text("「\(work.number) \(work.title)」の顔を、選んだ画像の人物の顔に入れ替えたものを新しく作ります。動画なら声や音はそのままです。入れ替える顔は、あなたが作った CG の人物など、使ってよい顔に限ります。実在の人の顔は使えません。")
            }
    }

    @ViewBuilder private var links: some View {
        switch work.state {
        case .running:
            Button("止める") { works.stop(work, in: store) }
        case .missing:
            Button("再リンク") { isRelinking = true }.help("ファイルの今の場所を選ぶ")
            Button("再生成") { works.repeatRequest(work, in: store) }.disabled(works.isBusy(store))
            Button("記録を削除") { works.forget(work, in: store) }.buttonStyle(.factoryLink(FactoryDesign.quiet))
        case .failed, .stopped:
            Button("再試行") { works.repeatRequest(work, in: store) }.disabled(works.isBusy(store))
            Button("削除") { works.forget(work, in: store) }.buttonStyle(.factoryLink(FactoryDesign.quiet))
        case .ready:
            if works.openID != work.id { Button("拡大") { works.openID = work.id } }
            if !work.isVideo {
                Button("動画にする") {
                    works.filmPicture = work.file
                    works.openID = nil
                    store.selectedSection = .film
                }
            }
            if work.file != nil {
                Button("顔を入れ替える") { isSwapping = true }.disabled(faceCheck.isRunning)
                    .accessibilityIdentifier(HarnessAccessibilityID.workSwap)
            }
            Button("再生成") { works.repeatRequest(work, in: store) }.disabled(works.isBusy(store))
            Button("出力フォルダへ") { works.reveal([work]) }
            Button("削除") { isDeleting = true }.buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
    }

    private func chooseFace() {
        guard let file = work.file else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "入れ替える顔の画像(あなたが作った CG の人物)を選びます"
        guard panel.runModal() == .OK, let face = panel.url else { return }
        faceCheck.start(face: face, video: file) { made in
            NSWorkspace.shared.activateFileViewerSelecting([made])
        }
    }
}

/// 「01 への指示」: what is asked here becomes a further work hanging from this one.
struct WorkInstruction: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    let work: Work

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FactoryInstructionBar(label: "\(work.number) への指示",
                                  prompt: work.isVideo ? "直したいことを書く（例：カメラの動きをゆっくりに）" : "直したいことを書く（例：空をもっと青く、人物はそのまま）",
                                  button: "指示する →", isEnabled: isEnabled) { works.instruct(work, $0, in: store) }
                .disabled(!isEnabled)
            if let reason { Text(reason).factoryCaption() }
        }
    }

    private var isEnabled: Bool { reason == nil }

    private var reason: String? {
        if !works.canInstruct(work, in: store) {
            return work.isVideo ? "この動画には続けて指示できません。直せるのは、静止画を使わずに作った会話の最後の動画だけです。" : "元のファイルがないため、指示できません。"
        }
        return works.isBusy(store) ? "前の生成が終わると指示できます。" : nil
    }
}

/// `N 件を選択中`: what can be done with several works at once.
struct WorkBatchBar: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    let isVideo: Bool
    @State private var isDeleting = false

    private var marked: [Work] { works.works(isVideo: isVideo).filter { works.marked.contains($0.id) } }

    var body: some View {
        if !marked.isEmpty {
            HStack(spacing: 22) {
                Text("\(marked.count) 件を選択中").font(.harness(size: 11, weight: .medium)).tracking(1.1).foregroundStyle(.white)
                Button("出力フォルダへ") { works.reveal(marked) }
                Button("削除") { isDeleting = true }
                Button("選択を解除") { works.marked = [] }.buttonStyle(.factoryLink(FactoryDesign.quiet))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .overlay { Rectangle().strokeBorder(FactoryDesign.selectionLine, lineWidth: 1) }
            .background(FactoryDesign.black)
            .padding(.horizontal, 30).padding(.vertical, 16)
            .confirmationDialog("\(marked.count) 件を削除しますか？", isPresented: $isDeleting) {
                Button("削除", role: .destructive) { works.delete(marked, in: store) }
                Button("やめる", role: .cancel) {}
            } message: { Text("ファイルは Mac のゴミ箱へ移り、会話からも外れます。生成中のものは残します。") }
        }
    }
}

/// The model of a kind of work, chosen where it is made.
struct WorkModelChoice: View {
    let purpose: ModelPurpose
    let settings: PurposeModelSettings
    @Binding var chosen: String

    var body: some View {
        FactoryChoice(label: "モデル", options: settings.catalog.options(for: purpose).map { ($0.id, WorkCatalog.shortModel($0.label)) },
                      selection: Binding(get: { chosen }, set: { chosen = $0; settings.choose($0, for: purpose) }))
    }
}

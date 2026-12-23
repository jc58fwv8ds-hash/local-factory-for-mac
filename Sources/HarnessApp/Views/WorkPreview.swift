import AppKit
import HarnessCore
import SwiftUI

/// One work alone, with what is known about it at the side (mock Screen 04). It takes the whole window below the bar.
struct WorkPreview: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    let work: Work
    @State private var showsPrompt = false

    /// 前 / 次 go through the works the screen shows that this one was opened from; missing ones have nothing to show.
    private var others: [Work] {
        let shown = works.shownGroups(isVideo: work.isVideo).flatMap(\.all).filter { $0.state == .ready }
        return shown.contains { $0.id == work.id } ? shown : works.works(isVideo: work.isVideo).filter { $0.state == .ready }
    }
    private var place: Int? { others.firstIndex { $0.id == work.id } }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            picture
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(30)
            side
                .frame(width: 300)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .leading) { Rectangle().fill(FactoryDesign.hairline).frame(width: 1) }
        }
        .task(id: work.file) { await works.facts.load(work.file) }
        .onExitCommand { works.openID = nil }
    }

    @ViewBuilder private var picture: some View {
        if let file = work.file, work.isVideo {
            VideoPreview(url: file).id(file)
                .aspectRatio(ratio, contentMode: .fit)
                .overlay { Rectangle().strokeBorder(FactoryDesign.selectionLine, lineWidth: 1) }
        } else if let file = work.file, let image = NSImage(contentsOf: file) {
            Image(nsImage: image).resizable().scaledToFit()
                .overlay { Rectangle().strokeBorder(FactoryDesign.selectionLine, lineWidth: 1) }
                .accessibilityLabel(work.title)
        } else {
            Text("ファイルを読めませんでした").factoryBody(dim: true)
        }
    }

    private var ratio: CGFloat {
        guard let size = works.facts.facts(for: work.file)?.size, size.height > 0 else { return 16 / 9 }
        return size.width / size.height
    }

    private var side: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button("← 前") { step(-1) }.disabled((place ?? 0) == 0).keyboardShortcut(.leftArrow, modifiers: [])
                    Spacer()
                    Button("次 →") { step(1) }.disabled(place.map { $0 + 1 >= others.count } ?? true).keyboardShortcut(.rightArrow, modifiers: [])
                    Spacer()
                    Button("閉じる") { works.openID = nil }.buttonStyle(.factoryLink(FactoryDesign.action)).keyboardShortcut(.cancelAction)
                }
                .buttonStyle(.factoryLink(FactoryDesign.dim))
                Text("\(work.isVideo ? "Film" : "Images") — \(work.number)".uppercased()).factoryLabel().padding(.top, 30)
                Text(work.title).font(.harness(size: 24, weight: .thin)).tracking(2.2).lineSpacing(4)
                    .foregroundStyle(.white).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(details, id: \.self) { Text($0) }
                    if let prompt {
                        Text("プロンプト：\(prompt)").foregroundStyle(FactoryDesign.dim).lineSpacing(6)
                            .lineLimit(showsPrompt ? nil : 3).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        if prompt.count > 60 {
                            Button(showsPrompt ? "短く表示" : "全文を見る") { showsPrompt.toggle() }.padding(.leading, -2).padding(.top, -6)
                        }
                    }
                }
                .font(.harness(size: 12)).foregroundStyle(FactoryDesign.link)
                .padding(.top, 22)
                WorkActions(store: store, works: works, work: work, isColumn: true)
                    .buttonStyle(.factoryLink(FactoryDesign.action))
                    .padding(.leading, -2).padding(.top, 26)
            }
            .padding(26)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }

    private var details: [String] {
        let facts = works.facts.facts(for: work.file)
        return [work.model.isEmpty ? nil : work.model, facts?.sizeText, facts?.secondsText,
                work.isVideo ? facts?.audioText : nil, work.dateText].compactMap { $0 }
    }

    private var prompt: String? {
        work.file.flatMap(WorkspaceStore.savedRecipe).map(\.prompt) ?? work.instruction
    }

    private func step(_ change: Int) {
        guard let place, others.indices.contains(place + change) else { return }
        works.openID = others[place + change].id
        works.selectedID = others[place + change].id
        showsPrompt = false
    }
}

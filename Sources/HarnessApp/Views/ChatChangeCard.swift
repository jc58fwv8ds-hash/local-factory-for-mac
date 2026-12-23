import HarnessCore
import SwiftUI

/// The entry of a chat message that asked for a code change: progress, what to check, and apply / details / undo.
/// Files and lines stay in the details (mock Screen 01: 「詳細は開いたときにだけ表示します」).
struct ChatChangeCard<Message: View>: View {
    let change: ChatChange
    @Bindable var store: WorkspaceStore
    @ViewBuilder let message: Message
    @State private var isShowingDiff = false
    @State private var isWorking = false

    var body: some View {
        FactoryEntry(label: label, note: statusWord) {
            VStack(alignment: .leading, spacing: 12) {
                message
                switch change.status {
                case .asking:
                    ChatQuestionsSection(change: change, store: store)
                case .running:
                    FactoryProgress(text: "計画 → 修正 → ビルド → テストを手元で実行しています")
                    Text("プロジェクトはまだ変更していません。").factoryCaption()
                    if let start = change.runStartedAt { RemainingTimeLabel(kind: "code", startedAt: start) }
                    FactoryLinks { Button("止める") { store.discardChatChange(change) } }
                case .failed(let message):
                    FactoryAttention(title: "作れませんでした", lines: [message], isFailure: true)
                case .discarded:
                    Text("この修正案は使いません(新しい指示に置き換えたか、やめました)。").factoryBody(dim: true)
                case .ready, .applied:
                    result
                }
            }
        }
        .sheet(isPresented: $isShowingDiff) { ChangeDetails(change: change) { isShowingDiff = false } }
    }

    private var label: String {
        switch change.status {
        case .asking: "Factory — Plan"
        case .running: "Factory — Working"
        case .ready, .applied, .failed: "Factory — Validation"
        case .discarded: "Factory"
        }
    }

    private var statusWord: String {
        switch change.status {
        case .asking: "作る前の確認"
        case .running: "作業中"
        case .ready: "まだ確かめていません"
        case .applied: "適用済み"
        case .failed: "作れませんでした"
        case .discarded: "取りやめ"
        }
    }

    @ViewBuilder private var result: some View {
        Text("テストに合格").font(.harness(size: 14)).tracking(1.4).foregroundStyle(FactoryDesign.okText)
        Text("変更は\(change.proposals.count)ファイル。詳細は開いたときにだけ表示します。").factoryBody(dim: true)
        if !change.cautions.isEmpty {
            FactoryAttention(title: "要確認", lines: change.cautions)
        }
        if change.status == .ready && change.isChecking {
            FactoryProgress(text: "具体例で確かめています。結果はここに追加します(適用はいつでもできます)")
        }
        if change.status == .ready && !change.examples.isEmpty { examples }
        FactoryLinks {
            if change.status == .ready {
                Button("適用する") { run { await store.applyChatChange(change) } }.buttonStyle(.factoryBox)
                    .padding(.trailing, 6)
            }
            Button("詳細を見る") { isShowingDiff = true }
            if change.status == .ready {
                Button("やめる") { store.discardChatChange(change) }
            } else {
                Button("すべて元に戻す") { run { await store.revertChatChange(change) } }
            }
        }
        .disabled(isWorking)
    }

    /// "この動きで合っていますか": measured results in the user's words; 違う opens other readings as follow-up instructions.
    private var examples: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("この動きで合っていますか？").font(.harness(size: 13)).foregroundStyle(.white)
            Text("依頼の境目にあたる場面を、修正したコードで実際に動かした結果です。").factoryCaption()
                .padding(.top, 5).padding(.bottom, 10)
            ForEach(change.examples) { example in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(example.situation) → \(example.quantity): \(Text(example.after).foregroundStyle(.white))")
                        if let before = example.before {
                            Text(before != example.after ? "(変更前は \(before))" : "(変更前と同じ)").foregroundStyle(FactoryDesign.dim)
                        }
                    }
                    .font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                    answer(example)
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .factoryLine(.top)
            }
        }
        .frame(maxWidth: FactoryText.entryWidth, alignment: .leading)
    }

    @ViewBuilder private func answer(_ example: ChatExample) -> some View {
        switch example.answer {
        case nil:
            HStack(spacing: 18) {
                Button("合っている") { store.answerExample(example, in: change, .right) }
                Button("違う") { store.answerExample(example, in: change, .wrong) }
            }
            .padding(.leading, -2)
        case .right:
            Text("確認済み").factoryCaption()
        case .wrong:
            Text(example.alternatives.isEmpty ? "正しい動きを下の入力欄に書いて送ると、この修正案に重ねて直します。"
                 : "どう直しますか？ 選ぶと続きの指示として送り、この修正案に重ねて作り直します。").factoryCaption()
            ForEach(example.alternatives, id: \.self) { alternative in
                Button(alternative) { store.chooseAlternative(alternative, for: example) }.padding(.leading, -2)
            }
            if !example.alternatives.isEmpty {
                Text("どれでもなければ、正しい動きを下の入力欄に書いて送ってください。").factoryCaption()
            }
        }
    }

    private func run(_ operation: @escaping () async -> Void) {
        isWorking = true
        Task { await operation(); isWorking = false }
    }
}

/// What a change does to the files: opened on request only.
private struct ChangeDetails: View {
    let change: ChatChange
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Details — \(change.proposals.count) files".uppercased()).factoryLabel()
                Spacer()
                Button("閉じる", action: close).keyboardShortcut(.cancelAction)
            }
            .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(change.proposals, id: \.relativePath) { proposal in
                        HStack(alignment: .firstTextBaseline) {
                            Text(proposal.relativePath + (proposal.operation == .creation ? " (新規)" : ""))
                                .font(.system(size: 12, design: .monospaced)).foregroundStyle(FactoryDesign.rowText)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text("+\(proposal.summary.addedLineCount) −\(proposal.summary.removedLineCount)")
                                .font(.harness(size: 11)).monospacedDigit().foregroundStyle(FactoryDesign.caption)
                        }
                        .padding(.top, 12)
                        .factoryLine(.top)
                        FileDiffPreview(proposal: proposal).frame(minHeight: 160, maxHeight: 360)
                    }
                }
            }
        }
        .padding(26)
        .frame(width: 760, height: 620)
        .background(FactoryDesign.black)
    }
}

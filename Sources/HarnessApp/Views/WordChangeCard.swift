import AppKit
import SwiftUI

/// The entry under a Word edit: each changed paragraph before → after, and apply (new file) / discard / undo.
struct WordChangeCard: View {
    let change: WordChange
    @Bindable var store: WorkspaceStore

    var body: some View {
        FactoryEntry(label: "Factory — 文書の直し", note: change.source.lastPathComponent) {
            VStack(alignment: .leading, spacing: 10) {
                switch change.status {
                case .running:
                    FactoryProgress(text: "直す部分を考えています。ファイルはまだ変更していません")
                    FactoryLinks { Button("止める") { store.discardWordChange(change) } }
                case .failed(let message):
                    FactoryAttention(title: "作れませんでした", lines: [message], isFailure: true)
                case .discarded:
                    Text("この直し案は使いません。").factoryBody(dim: true)
                case .ready, .applied:
                    VStack(spacing: 0) {
                        ForEach(Array(change.changes.enumerated()), id: \.offset) { _, paragraph in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(paragraph.before).strikethrough().foregroundStyle(FactoryDesign.muted)
                                Text(paragraph.after).foregroundStyle(FactoryDesign.bodyText)
                            }
                            .font(.harness(size: 13)).lineSpacing(6)
                            .padding(.vertical, 11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .factoryLine(.bottom)
                        }
                    }
                    .factoryLine(.top)
                    FactoryLinks {
                        if change.status == .ready {
                            Button("適用する(新しいファイルに書き出す)") { store.applyWordChange(change) }
                                .buttonStyle(.factoryBox).padding(.trailing, 6)
                            Button("やめる") { store.discardWordChange(change) }
                        } else if case .applied(let url) = change.status {
                            Button("開く") { NSWorkspace.shared.open(url) }
                            Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            Button("取り消す") { store.revertWordChange(change) }
                        }
                    }
                }
            }
        }
    }
}

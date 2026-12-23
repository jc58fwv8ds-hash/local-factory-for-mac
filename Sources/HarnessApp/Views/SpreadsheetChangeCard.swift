import AppKit
import SwiftUI

/// The entry under a spreadsheet edit: the before → after cells, and apply (new file) / discard / undo.
struct SpreadsheetChangeCard: View {
    let change: SpreadsheetChange
    @Bindable var store: WorkspaceStore

    var body: some View {
        FactoryEntry(label: "Factory — セルの書き換え", note: "\(change.source.lastPathComponent) ／ \(statusWord)") {
            VStack(alignment: .leading, spacing: 10) {
                switch change.status {
                case .running:
                    FactoryProgress(text: "書き換えるセルを考えています。ファイルはまだ変更していません")
                    FactoryLinks { Button("止める") { store.discardSpreadsheetChange(change) } }
                case .failed(let message):
                    FactoryAttention(title: "作れませんでした", lines: [message], isFailure: true)
                case .discarded:
                    Text("この書き換え案は使いません。").factoryBody(dim: true)
                case .ready, .applied:
                    VStack(spacing: 0) {
                        ForEach(Array(change.changes.prefix(40).enumerated()), id: \.offset) { _, cell in
                            FactoryChangeLine(place: "\(cell.sheet) \(cell.cell)", before: cell.before.isEmpty ? "(空)" : cell.before, after: cell.after)
                        }
                    }
                    .factoryLine(.top)
                    if change.changes.count > 40 { Text("ほか \(change.changes.count - 40) か所").factoryCaption() }
                    if change.edits.contains(where: { $0.formula != nil }) {
                        Text("数式の結果は、Excel で開いたときに計算されます。").factoryCaption()
                    }
                    FactoryLinks {
                        if change.status == .ready {
                            Button("適用する(新しいファイルに書き出す)") { store.applySpreadsheetChange(change) }
                                .buttonStyle(.factoryBox).padding(.trailing, 6)
                            Button("やめる") { store.discardSpreadsheetChange(change) }
                        } else if case .applied(let url) = change.status {
                            Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            Button("取り消す") { store.revertSpreadsheetChange(change) }
                        }
                    }
                }
            }
        }
    }

    private var statusWord: String {
        switch change.status {
        case .running: "作業中"
        case .ready: "下見・未適用"
        case .applied: "書き出し済み"
        case .failed: "作れませんでした"
        case .discarded: "取りやめ"
        }
    }
}

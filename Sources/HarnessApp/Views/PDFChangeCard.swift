import AppKit
import SwiftUI

/// The entry under a PDF edit: the steps in words, the resulting pages as pictures, and apply (new file) / discard / undo.
struct PDFChangeCard: View {
    let change: PDFChange
    @Bindable var store: WorkspaceStore

    var body: some View {
        FactoryEntry(label: "Factory — PDF の編集", note: change.files.map(\.lastPathComponent).joined(separator: "、")) {
            VStack(alignment: .leading, spacing: 12) {
                switch change.status {
                case .running:
                    FactoryProgress(text: "操作を考えています。ファイルはまだ変更していません")
                case .failed(let message):
                    FactoryAttention(title: "作れませんでした", lines: [message], isFailure: true)
                case .discarded:
                    Text("この編集案は使いません。").factoryBody(dim: true)
                case .ready, .applied:
                    VStack(spacing: 0) {
                        ForEach(Array(change.steps.enumerated()), id: \.offset) { index, step in
                            FactoryIndexLine(number: String(format: "%02d", index + 1), title: step)
                        }
                    }
                    .factoryLine(.top)
                    Text("できあがり: \(change.pageCount) ページ").factoryCaption()
                    HStack(spacing: 14) {
                        ForEach(Array(change.thumbnails.enumerated()), id: \.offset) { _, image in
                            Image(nsImage: image).resizable().scaledToFit().frame(height: 110)
                                .overlay(Rectangle().stroke(FactoryDesign.tileLine))
                        }
                    }
                    FactoryLinks {
                        if change.status == .ready {
                            Button("適用する(新しいファイルに書き出す)") { store.applyPDFChange(change) }
                                .buttonStyle(.factoryBox).padding(.trailing, 6)
                            Button("やめる") { store.discardPDFChange(change) }
                        } else if case .applied(let url) = change.status {
                            Button("開く") { NSWorkspace.shared.open(url) }
                            Button("Finder で表示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            Button("取り消す") { store.revertPDFChange(change) }
                        }
                    }
                }
            }
        }
    }
}

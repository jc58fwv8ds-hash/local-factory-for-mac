import HarnessCore
import SwiftUI

struct VisualAttachmentStrip: View {
    let session: VisualAttachmentSession
    let remove: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !session.items.isEmpty || session.isImporting {
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(session.items) { item in
                            attachment(item)
                        }
                        if session.isImporting { FactoryProgress(text: "文字も確認中") }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if let error = session.errorMessage {
                Text(error).font(.harness(size: 11)).foregroundStyle(FactoryDesign.failed)
            } else if !session.items.isEmpty {
                Text("画像はMac内の選択モデルだけに渡し、応答後に入力欄から外れます").factoryCaption()
            }
        }
        .padding(.bottom, session.items.isEmpty && !session.isImporting && session.errorMessage == nil ? 0 : 14)
    }

    private func attachment(_ item: VisualAttachmentItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(nsImage: item.preview)
                .resizable()
                .scaledToFill()
                .frame(width: 54, height: 54)
                .clipShape(Rectangle())
                .overlay { Rectangle().strokeBorder(FactoryDesign.tileLine) }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.descriptor.displayName)
                    .font(.harness(size: 12)).foregroundStyle(FactoryDesign.rowText)
                    .lineLimit(1)
                Text("\(item.descriptor.pixelWidth)×\(item.descriptor.pixelHeight) ／ \(inspection(item.textInspection))").factoryCaption()
                Button("外す") { remove(item.id) }
                    .buttonStyle(.factoryLink(FactoryDesign.quiet)).padding(.leading, -2).padding(.vertical, -4)
                    .help("この画像を外す")
                    .accessibilityIdentifier(HarnessAccessibilityID.commandImageRemove(item.id))
            }
        }
    }

    private func inspection(_ result: VisualTextInspection) -> String {
        switch result {
        case .found(let transcript): "文字を\(transcript.lines.count)行確認"
        case .noText: "文字なし"
        case .unavailable: "文字確認なし"
        }
    }
}

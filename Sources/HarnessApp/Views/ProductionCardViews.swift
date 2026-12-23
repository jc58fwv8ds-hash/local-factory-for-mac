import HarnessCore
import SwiftUI

extension ProductionCardKind {
    var name: String {
        switch self {
        case .imageGeneration: "画像"
        case .videoGeneration: "動画"
        case .fileChangeDiff: "ファイルの変更"
        case .plan: "計画"
        }
    }
}

extension ProductionCardStatus {
    var name: String {
        switch self {
        case .pending: "待機中"
        case .inProgress: "進行中"
        case .completed: "完了"
        case .failed: "失敗"
        }
    }
}

/// What a card of the iPhone link holds, opened below its row.
struct ProductionCardDetailView: View {
    let card: ProductionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch card.kind {
            case .imageGeneration: image
            case .videoGeneration: video
            case .fileChangeDiff: change
            case .plan: plan
            }
        }
        .padding(.leading, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryLine(.bottom)
    }

    @ViewBuilder private var image: some View {
        if let prompt = card.imagePayload?.prompt, !prompt.isEmpty { Text(prompt).factoryBody() }
        if let model = card.imagePayload?.modelID { FactoryValueLine(name: "モデル", value: model) }
        if let base64 = card.imagePayload?.generatedImageBase64, let data = Data(base64Encoded: base64), let picture = NSImage(data: data) {
            Image(nsImage: picture).resizable().scaledToFit().frame(maxWidth: 420, maxHeight: 420, alignment: .leading)
        }
    }

    @ViewBuilder private var video: some View {
        if let prompt = card.videoPayload?.prompt, !prompt.isEmpty { Text(prompt).factoryBody() }
        if let seconds = card.videoPayload?.durationSeconds { FactoryValueLine(name: "長さ", value: "\(seconds) 秒") }
        if let text = card.videoPayload?.videoURL, let url = URL(string: text) {
            Link("動画を開く", destination: url).buttonStyle(.factoryLink)
        }
    }

    @ViewBuilder private var change: some View {
        if let payload = card.diffPayload {
            if !payload.filePath.isEmpty {
                FactoryIndexLine(title: payload.filePath, state: "+\(payload.additions) −\(payload.deletions)")
            }
            Text(payload.diffText).font(.system(size: 11, design: .monospaced)).lineSpacing(4)
                .foregroundStyle(FactoryDesign.rowText).textSelection(.enabled)
        }
    }

    @ViewBuilder private var plan: some View {
        if let title = card.planPayload?.title, !title.isEmpty { Text(title).factoryBody() }
        ForEach(Array((card.planPayload?.steps ?? []).enumerated()), id: \.offset) { index, step in
            FactoryIndexLine(number: String(format: "%02d", index + 1), title: step)
        }
    }
}

import SwiftUI

// MARK: - ProductionCardKindIcon

enum ProductionCardKindIcon {
    static func symbol(for kind: ProductionCardKind) -> String {
        switch kind {
        case .imageGeneration: "photo"
        case .videoGeneration: "film.stack"
        case .fileChangeDiff: "arrow.left.arrow.right"
        case .plan: "list.bullet.clipboard"
        }
    }

    static func tint(for kind: ProductionCardKind) -> Color {
        switch kind {
        case .imageGeneration: .blue
        case .videoGeneration: .purple
        case .fileChangeDiff: .orange
        case .plan: .green
        }
    }
}

// MARK: - ProductionCardStatusBadge

struct ProductionCardStatusBadge: View {
    let status: ProductionCardStatus

    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint, in: Capsule())
    }

    private var label: String {
        switch status {
        case .pending: "待機中"
        case .inProgress: "進行中"
        case .completed: "完了"
        case .failed: "失敗"
        }
    }

    private var tint: Color {
        switch status {
        case .pending: .gray
        case .inProgress: .blue
        case .completed: .green
        case .failed: .red
        }
    }
}

// MARK: - ProductionCardListView

struct ProductionCardListView: View {
    let cards: [ProductionCard]

    var body: some View {
        List {
            ForEach(cards) { card in
                NavigationLink {
                    ProductionCardDetailView(card: card)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: ProductionCardKindIcon.symbol(for: card.kind))
                            .foregroundStyle(ProductionCardKindIcon.tint(for: card.kind))
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text(card.createdAt, style: .relative)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        ProductionCardStatusBadge(status: card.status)
                    }
                }
            }
        }
    }
}

// MARK: - ProductionCardDetailView

struct ProductionCardDetailView: View {
    let card: ProductionCard

    var body: some View {
        ScrollView {
            switch card.kind {
            case .imageGeneration:
                ProductionImageGenerationCardView(card: card)
            case .videoGeneration:
                ProductionVideoGenerationCardView(card: card)
            case .fileChangeDiff:
                ProductionFileChangeDiffCardView(card: card)
            case .plan:
                ProductionPlanCardView(card: card)
            }
        }
        .navigationTitle(card.title)
    }
}

// MARK: - ProductionImageGenerationCardView

struct ProductionImageGenerationCardView: View {
    let card: ProductionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let prompt = card.imagePayload?.prompt, !prompt.isEmpty {
                section(title: "プロンプト") {
                    Text(prompt)
                        .font(.body)
                }
            }
            if let modelID = card.imagePayload?.modelID {
                section(title: "モデル") {
                    Text(modelID)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
            if let base64 = card.imagePayload?.generatedImageBase64,
               let data = Data(base64Encoded: base64),
               let nsImage = NSImage(data: data) {
                section(title: "生成画像") {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding()
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

// MARK: - ProductionVideoGenerationCardView

struct ProductionVideoGenerationCardView: View {
    let card: ProductionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let prompt = card.videoPayload?.prompt, !prompt.isEmpty {
                section(title: "プロンプト") {
                    Text(prompt).font(.body)
                }
            }
            if let duration = card.videoPayload?.durationSeconds {
                section(title: "長さ") {
                    Text("\(duration) 秒")
                        .font(.callout)
                }
            }
            if let urlString = card.videoPayload?.videoURL,
               let url = URL(string: urlString) {
                section(title: "動画") {
                    Link(destination: url) {
                        HStack {
                            Image(systemName: "play.circle.fill")
                            Text("動画を開く")
                        }
                        .foregroundStyle(.blue)
                    }
                }
            }
        }
        .padding()
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

// MARK: - ProductionFileChangeDiffCardView

struct ProductionFileChangeDiffCardView: View {
    let card: ProductionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let path = card.diffPayload?.filePath, !path.isEmpty {
                section(title: "変更ファイル") {
                    Label(path, systemImage: "doc.text")
                        .font(.callout)
                }
            }
            if let diffPayload = card.diffPayload {
                section(title: "差分 (+\(diffPayload.additions) / -\(diffPayload.deletions))") {
                    Text(diffPayload.diffText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .padding()
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

// MARK: - ProductionPlanCardView

struct ProductionPlanCardView: View {
    let card: ProductionCard

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let title = card.planPayload?.title, !title.isEmpty {
                section(title: "概要") {
                    Text(title).font(.body)
                }
            }
            if let steps = card.planPayload?.steps {
                section(title: "手順") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            Label(step, systemImage: "\(index + 1).circle")
                                .font(.callout)
                        }
                    }
                }
            }
        }
        .padding()
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

import HarnessCore
import SwiftUI

/// A numbered row of the Models screen: name, two lines about it, what can be done at the right end.
private struct ModelRow<Trailing: View>: View {
    let number: Int
    let title: String
    let lines: [(text: String, isWarning: Bool)]
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(String(format: "%02d", number)).font(.harness(size: 10)).tracking(2)
                .foregroundStyle(FactoryDesign.muted).frame(width: 44, alignment: .leading).padding(.top, 3)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.harness(size: 13)).foregroundStyle(FactoryDesign.rowText)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.text).font(.harness(size: 11)).tracking(0.7)
                        .foregroundStyle(line.isWarning ? FactoryDesign.failed : FactoryDesign.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 18) { trailing }.padding(.top, -4)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .rowHover(shakes: false)
        .factoryLine(.bottom)
    }
}

struct CatalogCard: View {
    let number: Int
    let entry: ModelCatalogEntry
    let assessment: ModelFitAssessment
    let isInstalled: Bool
    let isBusy: Bool
    let install: () -> Void

    var body: some View {
        ModelRow(number: number, title: entry.displayName,
                 lines: [(entry.summary, false), ("\(entry.parameterLabel) ／ 約\(entry.estimatedSizeGB.formatted()) GB ／ \(fit)", isUnfit)]) {
            Button(isInstalled ? "インストール済み" : "インストール", action: install).disabled(isInstalled || isBusy)
        }
    }

    private var isUnfit: Bool { assessment.level == .notRecommended || assessment.level == .insufficientStorage }

    private var fit: String {
        switch assessment.level {
        case .suitable: "この Mac で無理なく使える見込みです"
        case .constrained: "同時に使うアプリを減らすと安定します"
        case .notRecommended: "この Mac には重すぎます。小さいモデルをすすめます"
        case .insufficientStorage: "安全な取得に必要な空き容量がありません"
        case .unknown: "容量を確認できていません"
        }
    }
}

struct InstalledModelRow: View {
    let number: Int
    let model: InstalledModel
    let isSelected: Bool
    let select: () -> Void
    let remove: () -> Void

    var body: some View {
        ModelRow(number: number, title: model.displayName, lines: [(facts, false)]) {
            if model.runtime == .ollama {
                Button("削除", action: remove).buttonStyle(.factoryLink(FactoryDesign.quiet)).help("モデルを削除")
            }
            if isSelected {
                Text("使用中").font(.harness(size: 11)).tracking(2.4).foregroundStyle(.white).padding(.vertical, 6)
            } else {
                Button("使用する", action: select)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var facts: String {
        [model.runtime.rawValue, model.sizeLabel, model.capabilities?.contains(.imageUnderstanding) == true ? "画像を確認できます" : nil]
            .compactMap { $0 }.joined(separator: " ／ ")
    }
}

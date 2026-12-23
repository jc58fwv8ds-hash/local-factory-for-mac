import HarnessCore
import SwiftUI

/// A project of the library, one row: number, name, what it is about, how far it is.
struct ActiveProjectCard: View {
    let number: Int
    let record: ProjectRecord
    let isSelected: Bool
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onArchive: () -> Void
    let onTrash: () -> Void

    var body: some View {
        ProjectRow(number: number, name: record.project.name, isSelected: isSelected,
                   lines: [record.project.summary.isEmpty ? "説明はまだありません" : record.project.summary, meta], onOpen: onOpen) {
            Button("開く", action: onOpen).accessibilityLabel("\(record.project.name)を開く")
            Button("編集", action: onEdit)
            Button("保管", action: onArchive)
            Button("ゴミ箱へ", action: onTrash).buttonStyle(.factoryLink(FactoryDesign.quiet))
        }
        .contextMenu {
            Button("開く", action: onOpen)
            Button("プロジェクト情報を編集", action: onEdit)
            Button("アーカイブ", action: onArchive)
            Divider()
            Button("ゴミ箱へ移動", role: .destructive, action: onTrash)
        }
    }

    private var meta: String {
        [record.project.stage.rawValue, "\(Int(record.project.progress * 100))%", record.origin == .imported ? source : nil]
            .compactMap { $0 }.joined(separator: " ／ ")
    }

    private var source: String {
        switch record.sourceInspection?.health {
        case .healthy: "ソース確認済み"
        case .limited: "ソースは一部だけ確認"
        case .missing: "ソースが見つからない"
        case .unreadable: "ソースを読めない"
        case nil: "ソースは未診断"
        }
    }
}

struct LifecycleProjectRow: View {
    let number: Int
    let record: ProjectRecord
    let onRestore: () -> Void
    let onTrash: () -> Void
    let onRemove: () -> Void

    var body: some View {
        ProjectRow(number: number, name: record.project.name, isSelected: false,
                   lines: [record.sourceLocation ?? record.project.summary].filter { !$0.isEmpty }, onOpen: nil) {
            Button("復元", action: onRestore)
            if record.lifecycle == .archived {
                Button("ゴミ箱へ", action: onTrash).buttonStyle(.factoryLink(FactoryDesign.quiet))
            } else {
                Button("一覧から削除", action: onRemove).buttonStyle(.factoryLink(FactoryDesign.quiet))
            }
        }
    }
}

private struct ProjectRow<Links: View>: View {
    let number: Int
    let name: String
    let isSelected: Bool
    let lines: [String]
    let onOpen: (() -> Void)?
    @ViewBuilder let links: Links

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(String(format: "%02d", number)).font(.harness(size: 11)).tracking(3.3)
                .foregroundStyle(FactoryDesign.dim).frame(width: 52, alignment: .leading).padding(.top, 2)
            VStack(alignment: .leading, spacing: 5) {
                Text(name).font(.harness(size: 13.5)).tracking(0.54)
                    .foregroundStyle(isSelected ? .white : FactoryDesign.action).lineLimit(1)
                ForEach(lines, id: \.self) { Text($0).factoryCaption().lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 18) { links }.padding(.top, -4)
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .onTapGesture { onOpen?() }
        .rowHover()
        .overlay(alignment: .leading) { if isSelected { Rectangle().fill(.white).frame(width: 1).offset(x: -14) } }
        .factoryLine(.bottom)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

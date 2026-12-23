import HarnessCore
import SwiftUI

enum ProjectLibraryScope: String, CaseIterable, Identifiable {
    case all = "すべて"
    case active = "制作中"
    case archived = "アーカイブ"
    case trashed = "ゴミ箱"

    var id: String { rawValue }

    var lifecycle: ProjectLifecycle? {
        switch self {
        case .all: nil
        case .active: .active
        case .archived: .archived
        case .trashed: .trashed
        }
    }
}

struct ProjectLibraryControls: View {
    @Binding var searchText: String
    @Binding var scope: ProjectLibraryScope
    @Binding var sort: ProjectLibrarySort

    var body: some View {
        HStack(spacing: 22) {
            FactoryField(prompt: "プロジェクトを検索", text: $searchText)
                .accessibilityIdentifier(HarnessAccessibilityID.projectSearch)
            if !searchText.isEmpty { Button("消す") { searchText = "" }.accessibilityLabel("検索を消去") }
            ForEach(ProjectLibraryScope.allCases) { item in
                Button(item.rawValue) { scope = item }.buttonStyle(.factoryMode(isSelected: scope == item))
                    .accessibilityAddTraits(scope == item ? .isSelected : [])
            }
            FactoryChoice(label: "並び順", options: ProjectLibrarySort.allCases.map { ($0, $0.rawValue) }, selection: $sort)
        }
        .padding(.vertical, 18)
        .factoryLine(.top, FactoryDesign.glassLineStrong)
        .factoryLine(.bottom, FactoryDesign.glassLineStrong)
        .padding(.top, 24)
    }
}

/// What the App has to say, over the top of the work area: words on black, no colour of its own.
struct WorkspaceNoticeBanner: View {
    let notice: WorkspaceNotice
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(notice.message).font(.harness(size: 13)).lineSpacing(5)
                .foregroundStyle(notice.kind == .error ? FactoryDesign.failed : FactoryDesign.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button("閉じる", action: onDismiss).accessibilityLabel("通知を閉じる")
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(FactoryDesign.black)
        .overlay { Rectangle().strokeBorder(FactoryDesign.selectionLine, lineWidth: 1) }
    }
}

struct ProjectLibraryEmptyState: View {
    let hasSearch: Bool
    let onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(hasSearch ? "一致するプロジェクトがありません。検索語や表示する分類を変えてみてください。"
                 : "この分類にプロジェクトはありません。新しいアイデアから制作を始められます。").factoryBody(dim: true)
            if !hasSearch { FactoryLinks { Button("新規プロジェクトを作成", action: onCreate) } }
        }
        .padding(.vertical, 26)
    }
}

import SwiftUI

/// Project picker (2026-12-09): lists `store.projectList`, highlights `store.activeProject`, and reports a tap
/// via `onSelect` rather than mutating `store` itself — the caller decides what selecting a project means
/// (see AgentView's sheet, and ProjectListTests for the exact contract this view is held to).
struct ProjectListView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: AgentStore
    @State private var searchText = ""
    var onSelect: (UUID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryHead(eyebrow: "Remote — Projects", title: "プロジェクト", sub: nil as Text?) { Button("閉じる") { dismiss() } }
            FactoryField(prompt: "プロジェクト名で検索", text: $searchText).padding(.vertical, 14).factoryLine(.bottom, FactoryDesign.searchLine)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(filteredSummaries.enumerated()), id: \.element.id) { index, summary in
                        IndexRow(number: String(format: "%02d", index + 1), name: summary.name,
                                 meta: summary.lastOpened.formatted(date: .abbreviated, time: .shortened),
                                 isSelected: store.activeProject?.id == summary.id) { onSelect(summary.id) }
                    }
                    if filteredSummaries.isEmpty {
                        Text("一致するプロジェクトがありません").factoryBody(dim: true).padding(.vertical, 24)
                    }
                }
            }
        }
        .padding(30)
        .frame(width: 520, height: 560)
        .background(FactoryDesign.black)
    }

    private var filteredSummaries: [ProjectSummary] {
        guard !searchText.isEmpty else { return store.projectList }
        return store.projectList.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
}

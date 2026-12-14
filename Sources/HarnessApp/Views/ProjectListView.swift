import SwiftUI

/// Project picker (2026-12-09): lists `store.projectList`, highlights `store.activeProject`, and reports a tap
/// via `onSelect` rather than mutating `store` itself — the caller decides what selecting a project means
/// (see AgentView's sheet, and ProjectListTests for the exact contract this view is held to).
struct ProjectListView: View {
    @Bindable var store: AgentStore
    @State private var searchText = ""
    var onSelect: (UUID) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            List {
                if filteredSummaries.isEmpty {
                    emptyStateRow
                } else {
                    ForEach(filteredSummaries) { summary in
                        projectRow(summary)
                    }
                }
            }
            .searchable(text: $searchText, prompt: "プロジェクト名で検索")
            .navigationTitle("プロジェクト")
        }
    }

    private var filteredSummaries: [ProjectSummary] {
        guard !searchText.isEmpty else { return store.projectList }
        return store.projectList.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    @ViewBuilder
    private func projectRow(_ summary: ProjectSummary) -> some View {
        Button {
            onSelect(summary.id)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(.teal)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(summary.lastOpened.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if store.activeProject?.id == summary.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.blue)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var emptyStateRow: some View {
        HStack {
            Spacer()
            VStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text("一致するプロジェクトがありません")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 24)
            Spacer()
        }
    }
}

// MARK: - Preview

#Preview {
    ProjectListView(store: AgentStore())
}

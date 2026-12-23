import HarnessCore
import SwiftUI

struct WorkPlanEditorView: View {
    @Bindable var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var editorTarget: WorkItemEditorTarget?
    @State private var pendingRemoval: WorkItem?

    var body: some View {
        FactorySheet(eyebrow: "Plan", title: "制作計画",
                     sub: "作業の順序と状態を整理します。変更はプロジェクト記憶へ保存されます。", onClose: { dismiss() }) {
            FactoryEntry(label: "Index — 作業", isLast: true) {
                if store.project.workItems.isEmpty {
                    Text("制作計画はまだありません。").factoryBody().padding(.bottom, 12)
                }
                ForEach(Array(store.project.workItems.enumerated()), id: \.element.id) { index, item in
                    WorkPlanEditorRow(
                        number: index + 1,
                        item: item,
                        canMoveUp: index > 0,
                        canMoveDown: index < store.project.workItems.count - 1,
                        onStatusChange: { store.setWorkItemStatus($0, for: item.id) },
                        onMoveUp: { store.moveWorkItem(item.id, by: -1) },
                        onMoveDown: { store.moveWorkItem(item.id, by: 1) },
                        onEdit: { editorTarget = .edit(item) },
                        onRemove: { pendingRemoval = item }
                    )
                }
                Button(store.project.workItems.isEmpty ? "最初の作業を追加" : "作業を追加") { editorTarget = .add }
                    .padding(.top, 14)
            }
        }
        .frame(width: 720, height: 600)
        .sheet(item: $editorTarget) { target in
            WorkItemFormView(target: target) { draft in
                if let itemID = target.workItemID {
                    return store.updateWorkItem(itemID, from: draft)
                }
                return store.addWorkItem(draft)
            }
        }
        .alert(
            "作業項目を削除しますか？",
            isPresented: removalBinding,
            presenting: pendingRemoval
        ) { item in
            Button("キャンセル", role: .cancel) { pendingRemoval = nil }
            Button("削除", role: .destructive) {
                store.removeWorkItem(item.id)
                pendingRemoval = nil
            }
        } message: { item in
            Text("「\(item.title)」を制作計画から削除します。ソースファイルは変更しません。")
        }
    }

    private var removalBinding: Binding<Bool> {
        Binding(
            get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } }
        )
    }
}

private struct WorkPlanEditorRow: View {
    let number: Int
    let item: WorkItem
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onStatusChange: (WorkStatus) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(String(format: "%02d", number)).font(.harness(size: 10)).tracking(2)
                .foregroundStyle(FactoryDesign.muted)
                .frame(width: 44, alignment: .leading)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.harness(size: 13)).lineSpacing(4)
                    .foregroundStyle(item.status == .completed ? FactoryDesign.muted : FactoryDesign.rowText)
                if !item.detail.isEmpty { Text(item.detail).factoryCaption().lineLimit(2) }
                HStack(spacing: 18) {
                    FactoryTextLink(title: "上へ", isDim: true, action: onMoveUp).disabled(!canMoveUp).help("上へ移動")
                    FactoryTextLink(title: "下へ", isDim: true, action: onMoveDown).disabled(!canMoveDown).help("下へ移動")
                    FactoryTextLink(title: "編集", isDim: true, action: onEdit)
                    FactoryTextLink(title: "削除", isDim: true, action: onRemove)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FactoryChoice(label: "状態", options: WorkStatus.allCases.map { ($0, $0.displayName) },
                          selection: Binding(get: { item.status }, set: { onStatusChange($0) }),
                          color: item.status == .active ? FactoryDesign.live : FactoryDesign.link)
        }
        .padding(.vertical, 11)
        .factoryLine(.bottom)
    }
}

private struct WorkItemEditorTarget: Identifiable {
    let id = UUID()
    let workItemID: UUID?
    let draft: WorkItemDraft

    static let add = WorkItemEditorTarget(workItemID: nil, draft: WorkItemDraft())

    static func edit(_ item: WorkItem) -> WorkItemEditorTarget {
        WorkItemEditorTarget(workItemID: item.id, draft: WorkItemDraft(item: item))
    }
}

private struct WorkItemFormView: View {
    let target: WorkItemEditorTarget
    let onSave: (WorkItemDraft) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft: WorkItemDraft

    init(target: WorkItemEditorTarget, onSave: @escaping (WorkItemDraft) -> Bool) {
        self.target = target
        self.onSave = onSave
        _draft = State(initialValue: target.draft)
    }

    var body: some View {
        FactorySheet(eyebrow: "Plan", title: target.workItemID == nil ? "作業を追加" : "作業を編集", onClose: { dismiss() }) {
            FactoryEntry(label: "Work — 作業", isLast: true, spacing: 18) {
                FactoryFormField(label: "名前", prompt: "例：画面構成を決める", text: $draft.title)
                FactoryFormField(label: "詳細", prompt: "完了条件や注意点", text: $draft.detail, lineLimit: 2...4)
                HStack(spacing: 18) {
                    Text("状態").factoryCaption()
                    FactoryChoice(label: "状態", options: WorkStatus.allCases.map { ($0, $0.displayName) }, selection: $draft.status)
                }
            }
        } footer: {
            Spacer(minLength: 0)
            Button("保存") {
                if onSave(draft) { dismiss() }
            }
            .buttonStyle(.factoryBox)
            .disabled(!draft.isValid)
            .keyboardShortcut(.defaultAction)
        }
        .frame(width: 520, height: 460)
    }
}

private extension WorkStatus {
    var displayName: String {
        switch self {
        case .completed: "完了"
        case .active: "進行中"
        case .pending: "未着手"
        case .needsAttention: "確認待ち"
        }
    }
}

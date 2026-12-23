import HarnessCore
import SwiftUI

/// A project or chat in the index. It can be deleted from here: the link that appears under the pointer, or the row's
/// menu, after a question. It goes to Local Factory's bin, not out of reach.
struct ProjectSidebarRow: View {
    let record: ProjectRecord
    let number: Int
    let isSelected: Bool
    var isGenerating = false
    let action: () -> Void
    let onDelete: () -> Void
    @State private var isHovering = false
    @State private var isConfirming = false

    private var isLight: Bool { isSelected || isHovering }

    var body: some View {
        // The link sits beside the row's button, not inside it (2026-11-04: nested, pressing the row through accessibility
        // pressed the bin).
        HStack(spacing: 0) {
            Button(action: action) {
                IndexRowText(number: String(format: "%02d", number), name: record.project.name, live: live, meta: meta, isLight: isLight)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(HarnessAccessibilityID.sidebarProject(record.id))

            if isHovering {
                Button("削除") { isConfirming = true }
                    .buttonStyle(.factoryLink(FactoryDesign.arrow, tracking: 1))
                    .accessibilityLabel("「\(record.project.name)」を削除")
            }
        }
        .indexRowGround(isLight: isLight, isHovering: $isHovering)
        .contextMenu {
            Button("削除", role: .destructive) { isConfirming = true }
        }
        .confirmationDialog("「\(record.project.name)」を削除しますか？", isPresented: $isConfirming) {
            Button("削除", role: .destructive, action: onDelete)
            Button("やめる", role: .cancel) {}
        } message: {
            Text("左の欄の「TRASH — ゴミ箱」へ移します。そこから元に戻せます。")
        }
    }

    private var items: [WorkItem] { record.project.workItems }

    private var live: String? {
        if record.effectiveKind == .chat { return isGenerating ? "● 応答中" : nil }
        return isGenerating || items.contains { $0.status == .active } ? "● 制作中" : nil
    }

    private var meta: String {
        if record.effectiveKind == .chat {
            return record.lastOpenedAt.formatted(.dateTime.month().day().hour().minute().locale(Locale(identifier: "ja_JP")))
        }
        let done = items.count { $0.status == .completed }
        let count = items.isEmpty ? "" : "\(done) / \(items.count)"
        if live != nil { return count.isEmpty ? "" : "作業計画 \(count)" }
        let state = items.contains { $0.status == .needsAttention } ? "確認待ち" : record.project.stage.rawValue
        return count.isEmpty ? state : "\(state)　\(count)"
    }
}

/// What was deleted from the index, in the same mode: put back or removed for good (2026-11-04: chat mode had no way to
/// the bin, so a deleted chat could not be found).
struct SidebarTrashSection: View {
    @Bindable var store: WorkspaceStore
    @Binding var isOpen: Bool
    @State private var deleting: ProjectRecord?
    @State private var emptying = false

    private var records: [ProjectRecord] {
        store.library.trashedRecords.filter { $0.effectiveKind == store.workspaceMode.kind }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(records) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.project.name).font(.harness(size: 13.5)).tracking(0.54).foregroundStyle(FactoryDesign.action).lineLimit(2)
                    HStack(spacing: 18) {
                        Button("戻す") { store.restoreProject(record.id) }.buttonStyle(.factoryLink)
                        Button("完全に削除", role: .destructive) { deleting = record }.buttonStyle(.factoryLink(FactoryDesign.quiet))
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .factoryLine(.top, FactoryDesign.hairline)
            }
            HStack(spacing: 18) {
                // All at once (2026-11-10, the user: 「サイドバーのゴミ箱を空にする機能が見当たらない」).
                if records.isEmpty {
                    Text("ゴミ箱は空です").factoryCaption()
                } else {
                    Button("ゴミ箱を空にする", role: .destructive) { emptying = true }.buttonStyle(.factoryLink)
                        .accessibilityIdentifier(HarnessAccessibilityID.sidebarEmptyTrash)
                }
                Spacer(minLength: 0)
                Button("閉じる") { isOpen = false }.buttonStyle(.factoryLink(FactoryDesign.quiet))
            }
            .padding(.horizontal, 8).padding(.vertical, 11)
            .factoryLine(.top, FactoryDesign.hairline)
        }
        .alert("完全に削除しますか?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { record in
            Button("キャンセル", role: .cancel) {}
            Button("完全に削除", role: .destructive) { store.deleteProjectCompletely(record.id) }
        } message: { record in
            Text("「\(record.project.name)」の会話と、その中で作った画像・動画を消します。元に戻せません。つないだフォルダの中身は消しません。")
        }
        .alert("ゴミ箱を空にしますか?", isPresented: $emptying) {
            Button("キャンセル", role: .cancel) {}
            Button("空にする", role: .destructive) { store.emptyTrash(records.map(\.id)) }
        } message: {
            Text("ゴミ箱の \(records.count) 件の会話と、その中で作った画像・動画を消します。元に戻せません。つないだフォルダの中身は消しません。")
        }
    }
}

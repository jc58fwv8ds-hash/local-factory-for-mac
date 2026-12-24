import HarnessCore
import SwiftUI

/// The lower part of the left column: what the open screen can show, numbered. While something is searched for it lists
/// what was found instead, from every screen.
struct SidebarIndex: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    @Binding var searchText: String
    @Binding var isTrashOpen: Bool

    private var search: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased()).factoryLabel().padding(.top, 26).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 0) {
                    if isTrashOpen {
                        SidebarTrashSection(store: store, isOpen: $isTrashOpen)
                    } else if !search.isEmpty {
                        found
                    } else {
                        switch store.selectedSection {
                        case .images: filters(isVideo: false, [.all, .made, .derived])
                        case .film, .training: filters(isVideo: true, [.all, .running, .done])
                        case .agents: AgentIndex(store: store, works: works)
                        default: projects
                        }
                    }
                }
                .factoryLine(.bottom, FactoryDesign.hairline)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.never)
            .padding(.horizontal, -8)
        }
    }

    private var title: String {
        if isTrashOpen { return "Trash — ゴミ箱" }
        if !search.isEmpty { return "Index — 検索結果" }
        return switch store.selectedSection {
        case .images: "Index — Images"
        case .film, .training: "Index — Film"
        case .agents: "Index — Agents"
        default: store.workspaceMode == .chat ? "Index — Chats" : "Index — Projects"
        }
    }

    // MARK: - Projects

    @ViewBuilder
    private var projects: some View {
        ForEach(Array(store.modeRecords.enumerated()), id: \.element.id) { index, record in
            row(record, number: index + 1)
        }
        IndexRow(number: "All", name: "すべて見る", meta: "整理・保管・フォルダの読み込み", isSelected: store.selectedSection == .projects,
                 identifier: HarnessAccessibilityID.sidebarProjects) { store.selectedSection = .projects }
        IndexRow(number: "New", name: store.workspaceMode == .chat ? "新しいチャット" : "新規プロジェクト",
                 meta: store.workspaceMode == .chat ? "会話を始める" : "名前と作りたいものを決めて始める",
                 identifier: HarnessAccessibilityID.sidebarNewProject) {
            if store.workspaceMode == .chat { store.startNewChat() } else { store.isShowingNewProject = true }
        }
    }

    private func row(_ record: ProjectRecord, number: Int) -> some View {
        let isOpen = store.library.selectedProjectID == record.id && store.selectedSection == .home
        return ProjectSidebarRow(record: record, number: number, isSelected: isOpen,
                                 isGenerating: store.library.selectedProjectID == record.id && store.isGeneratingSelectedProject) {
            open(record)
        } onDelete: {
            store.deleteFromSidebar(record.id)
        }
    }

    private func open(_ record: ProjectRecord) {
        let mode: WorkspaceMode = record.effectiveKind == .chat ? .chat : .code
        if store.workspaceMode != mode { store.switchMode(mode) }
        guard store.workspaceMode == mode else { return }
        store.selectProject(record.id)
        searchText = ""
    }

    // MARK: - Works

    @ViewBuilder
    private func filters(isVideo: Bool, _ always: [WorksModel.Filter]) -> some View {
        let more = [WorksModel.Filter.failed, .missing].filter { works.count($0, isVideo: isVideo) > 0 }
        ForEach(always + more, id: \.self) { filter in
            let count = works.count(filter, isVideo: isVideo)
            let amount = "\(count) \(isVideo ? "本" : "枚")"
            IndexRow(number: filter.label, name: filter.name,
                     live: filter == .running && count > 0 ? "● \(amount)" : nil,
                     meta: filter == .running && count > 0 ? "" : amount,
                     isSelected: (works.filter[isVideo] ?? .all) == filter && store.selectedSection != .training) {
                works.filter[isVideo] = filter
                store.selectedSection = isVideo ? .film : .images
            }
        }
    }

    // MARK: - Search

    @ViewBuilder
    private var found: some View {
        let records = store.library.activeRecords.filter { $0.project.name.localizedCaseInsensitiveContains(search) }
        let matches = works.matching(search)
        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in row(record, number: index + 1) }
        ForEach(matches) { work in
            IndexRow(number: work.number, name: work.title,
                     meta: [work.isVideo ? "動画" : "画像", work.model].filter { !$0.isEmpty }.joined(separator: " ／ "),
                     isSelected: works.selectedID == work.id) {
                works.filter[work.isVideo] = .all
                works.selectedID = work.id
                store.selectedSection = work.isVideo ? .film : .images
            }
        }
        if records.isEmpty, matches.isEmpty {
            Text("一致するプロジェクトも作品もありません").factoryCaption()
                .frame(maxWidth: .infinity, alignment: .leading).padding(8).padding(.bottom, 6)
        }
    }
}

extension WorksModel.Filter {
    var label: String {
        switch self {
        case .all: "All"
        case .made: "Gen"
        case .derived: "Edit"
        case .running: "Run"
        case .done: "Done"
        case .failed: "Fail"
        case .missing: "Lost"
        }
    }

    var name: String {
        switch self {
        case .all: "すべて"
        case .made: "生成"
        case .derived: "派生"
        case .running: "生成中"
        case .done: "完成"
        case .failed: "失敗・中止"
        case .missing: "元ファイルなし"
        }
    }
}

/// One row of the index (`.proj`): number, name, one line of state. White with black text when open or under the pointer.
struct IndexRow: View {
    let number: String
    let name: String
    var live: String?
    var meta = ""
    var isSelected = false
    /// Set on the button itself, before `indexRowGround`'s own gesture (`sandCrumble`): an identifier placed outside that
    /// gesture's view is not forwarded to this button's action by a synthetic press (2026-12-25, found through Eden's
    /// AXPress on 「すべて見る」 and 「New」 reaching the row but never firing `action`; `ProjectSidebarRow` already avoided
    /// this by the same placement, after a 2026-11-04 accessibility press landing on the wrong nested element).
    var identifier: String?
    let action: () -> Void
    @State private var isHovering = false

    private var isLight: Bool { isSelected || isHovering }

    var body: some View {
        Button(action: action) { IndexRowText(number: number, name: name, live: live, meta: meta, isLight: isLight) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier ?? "")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .indexRowGround(isLight: isLight, isHovering: $isHovering)
    }
}

struct IndexRowText: View {
    let number: String
    let name: String
    let live: String?
    let meta: String
    let isLight: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(number).font(.harness(size: 11)).tracking(3.3).foregroundStyle(FactoryDesign.dim)
            Text(name).font(.harness(size: 13.5)).tracking(0.54)
                .foregroundStyle(isLight ? Color.black : FactoryDesign.action)
            HStack(spacing: 0) {
                if let live { Text(live).foregroundStyle(isLight ? FactoryDesign.liveOnWhite : FactoryDesign.live) }
                if !meta.isEmpty { Text(live == nil ? meta : "　" + meta).foregroundStyle(isLight ? FactoryDesign.arrow : FactoryDesign.quiet) }
            }
            .font(.harness(size: 10.5)).padding(.top, 3)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 8).padding(.top, 14).padding(.bottom, 14)
        .contentShape(Rectangle())
    }
}

extension View {
    func indexRowGround(isLight: Bool, isHovering: Binding<Bool>) -> some View {
        padding(.trailing, 8)
            .background(isLight ? Color.white : .clear)
            .factoryLine(.top, FactoryDesign.hairline)
            .onHover { isHovering.wrappedValue = $0 }
            .rowHover()
            .sandCrumble()
    }
}

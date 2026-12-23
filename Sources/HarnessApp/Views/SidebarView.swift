import HarnessCore
import SwiftUI

/// The left column: search over projects and works, the menu, the two utilities, and the index of the open screen.
struct SidebarView: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    @State private var searchText = ""
    @State private var isTrashOpen = false

    private var trashedCount: Int {
        store.library.trashedRecords.count { $0.effectiveKind == store.workspaceMode.kind }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FactoryField(prompt: "検索 — プロジェクト・作品", text: $searchText, size: 12, tracking: 1.4)
                .padding(.top, 2).padding(.bottom, 13)
                .factoryLine(.bottom, FactoryDesign.searchLine)

            label("Menu")
            entry("Projects", store.selectedSection == .home || store.selectedSection == .projects,
                  HarnessAccessibilityID.sidebarHome) { works.returnToMode(in: store); store.selectedSection = .home }
            entry("Images", store.selectedSection == .images, HarnessAccessibilityID.sidebarImages) { store.selectedSection = .images }
            entry("Film", [.film, .training].contains(store.selectedSection), HarnessAccessibilityID.sidebarFilm) { store.selectedSection = .film }
            entry("Agents", store.selectedSection == .agents, HarnessAccessibilityID.sidebarAgents) { store.selectedSection = .agents }
            entry("Models", store.selectedSection == .models, HarnessAccessibilityID.sidebarModels) { store.selectedSection = .models }
            entry("Apps", store.selectedSection == .apps, HarnessAccessibilityID.sidebarApps) { store.selectedSection = .apps }
            entry("Remote", store.selectedSection == .agent, HarnessAccessibilityID.sidebarRemote) { store.selectedSection = .agent }
            entry("Settings", isSettings, HarnessAccessibilityID.sidebarAppearance) { store.selectedSection = .settings }

            label("Utility")
            entry("Output — 出力フォルダ", false, HarnessAccessibilityID.sidebarOutput) { store.openOutputFolder() }
            entry("Trash — ゴミ箱（\(trashedCount)）", isTrashOpen, HarnessAccessibilityID.sidebarTrash) { isTrashOpen.toggle() }

            SidebarIndex(store: store, works: works, searchText: $searchText, isTrashOpen: $isTrashOpen)
        }
        .padding(.horizontal, 22).padding(.top, 26)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Voices, training and the developer's screen are reached from Settings and Film.
    private var isSettings: Bool { [.settings, .voices, .developer].contains(store.selectedSection) }

    private func label(_ title: String) -> some View {
        Text(title.uppercased()).factoryLabel().padding(.top, 26).padding(.bottom, 12)
    }

    private func entry(_ title: String, _ isSelected: Bool, _ id: String, action: @escaping () -> Void) -> some View {
        Button(title.uppercased(), action: action)
            .buttonStyle(SidebarEntryStyle(isSelected: isSelected))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(id)
            .padding(.horizontal, -8)
    }
}

/// One menu entry: grey, white when open, white ground under the pointer, one shake when pressed.
private struct SidebarEntryStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        SidebarEntryBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct SidebarEntryBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .font(.harness(size: 12)).tracking(2.6).lineLimit(1)
            .foregroundStyle(isHovering ? Color.black : isSelected ? .white : FactoryDesign.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(isHovering ? Color.white : .clear)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .rowHover(shakes: false)
            .burst(on: configuration.isPressed)
    }
}

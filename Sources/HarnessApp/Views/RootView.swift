import AppKit
import HarnessCore
import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var store: WorkspaceStore
    @State private var isShowingAppearanceSettings = false
    @AppStorage(StudioLayout.sidebarKey) private var isSidebarVisible = true
    @AppStorage(StudioLayout.inspectorKey) private var isInspectorVisible = false

    var body: some View {
        HStack(spacing: 0) {
            // The sidebar stays visible outside a project; inside one it opens and closes from the project bar.
            if isSidebarVisible || !store.hasSelectedProject || store.selectedSection != .home {
                SidebarView(
                    store: store,
                    onAppearance: { isShowingAppearanceSettings = true }
                )
                    .frame(width: 252)

                Divider().opacity(0.55)
            }

            if store.selectedSection == .apps {
                AppleAppLibraryView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.selectedSection == .developer {
                DogfoodShadowView(sourcePath: store.library.selectedRecord?.sourceLocation)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.selectedSection == .agent {
                AgentView(agent: AgentStore.shared, onInstallRemoteApp: { store.selectedSection = .apps })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.selectedSection == .training {
                TrainingView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.selectedSection == .voices {
                VoiceLibraryView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.selectedSection == .projects {
                ProjectLibraryView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.hasSelectedProject && store.selectedProjectIsInMode {
                StudioView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isInspectorVisible, store.workspaceMode != .chat {
                    Divider().opacity(0.55)

                    ActivityInspectorView(store: store)
                        .frame(width: 272)
                        .transition(.move(edge: .trailing))
                }
            } else {
                EmptyProjectView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(FactoryDesign.black)
        .foregroundStyle(FactoryDesign.text)
        .sheet(isPresented: $store.isShowingModelManager) {
            ModelManagerView(store: store)
        }
        .sheet(isPresented: $store.isShowingNewProject) {
            NewProjectView(store: store)
        }
        .sheet(isPresented: $store.isShowingComputerOperator) {
            ComputerOperatorView(store: store)
        }
        .sheet(isPresented: $isShowingAppearanceSettings) {
            AppearanceSettingsView()
        }
        .overlay(alignment: .top) {
            if let notice = store.notice {
                WorkspaceNoticeBanner(notice: notice, onDismiss: store.dismissNotice)
                    .frame(maxWidth: 560)
                    .padding(.top, 14)
                    .shadow(color: .black.opacity(0.09), radius: 12, y: 5)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.notice)
        .task { store.monitorSelectedSourceIfNeeded(minimumInterval: 0) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.monitorSelectedSourceIfNeeded()
            }
        }
    }
}

private struct SidebarView: View {
    @Bindable var store: WorkspaceStore
    let onAppearance: () -> Void
    @State private var searchText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("LOCAL FACTORY")
                .font(.harness(size: 11, weight: .light))
                .tracking(4.5)
                .foregroundStyle(Color(white: 0.82))
                .accessibilityIdentifier(HarnessAccessibilityID.root)
                .frame(maxWidth: .infinity)
                .padding(.top, 20)

            TextField("検索 — プロジェクト・作品", text: $searchText)
                .textFieldStyle(.plain)
                .font(.harness(size: 12, weight: .light))
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(FactoryDesign.hairline).frame(height: 1)
                        .padding(.horizontal, 22)
                }

            HStack(spacing: 26) {
                ForEach(WorkspaceMode.allCases) { mode in
                    Button(mode.title.uppercased()) { store.switchMode(mode) }
                        .buttonStyle(.plain)
                        .font(.harness(size: 11, weight: .light))
                        .tracking(2.6)
                        .foregroundStyle(store.workspaceMode == mode ? Color.white : FactoryDesign.muted)
                        .overlay(alignment: .bottom) {
                            if store.workspaceMode == mode {
                                Rectangle().fill(FactoryDesign.live).frame(height: 1).offset(y: 5)
                            }
                        }
                }
                Spacer()
            }
            .padding(.horizontal, 22)
            .accessibilityIdentifier(HarnessAccessibilityID.sidebarMode)

            VStack(spacing: 5) {
                SidebarButton(
                    title: "ホーム",
                    systemImage: "square.grid.2x2",
                    accessibilityID: HarnessAccessibilityID.sidebarHome,
                    isSelected: store.selectedSection == .home
                ) { store.selectedSection = .home }

                if store.workspaceMode == .code {
                SidebarButton(
                    title: "プロジェクト",
                    systemImage: "folder",
                    accessibilityID: HarnessAccessibilityID.sidebarProjects,
                    isSelected: store.selectedSection == .projects
                ) { store.selectedSection = .projects }

                SidebarButton(
                    title: "アプリ",
                    systemImage: "square.grid.3x3.square",
                    accessibilityID: HarnessAccessibilityID.sidebarApps,
                    isSelected: store.selectedSection == .apps
                ) { store.selectedSection = .apps }
                }

                SidebarButton(
                    title: "AIモデル",
                    systemImage: "brain.head.profile",
                    accessibilityID: HarnessAccessibilityID.sidebarModels,
                    isSelected: store.selectedSection == .models
                ) {
                    store.selectedSection = .models
                    store.isShowingModelManager = true
                }

                if store.workspaceMode == .chat {
                SidebarButton(
                    title: "エージェント",
                    systemImage: "cursorarrow.motionlines",
                    accessibilityID: "sidebar-agent",
                    isSelected: store.selectedSection == .agent
                ) { store.selectedSection = .agent }
                SidebarButton(
                    title: "声",
                    systemImage: "waveform",
                    accessibilityID: HarnessAccessibilityID.sidebarVoices,
                    isSelected: store.selectedSection == .voices
                ) {
                    store.openVoiceLibrary()
                }
                }
                SidebarButton(
                    title: "出力フォルダ",
                    systemImage: "folder",
                    accessibilityID: "sidebar-output-folder",
                    isSelected: false
                ) { store.openOutputFolder() }
                if store.workspaceMode == .chat {
                SidebarButton(
                    title: "学習",
                    systemImage: "square.stack.3d.up",
                    accessibilityID: "sidebar-training",
                    isSelected: store.selectedSection == .training
                ) { store.selectedSection = .training }
                }
#if DEBUG
                if store.workspaceMode == .code {
                SidebarButton(
                    title: "開発",
                    systemImage: "hammer",
                    accessibilityID: "sidebar-developer",
                    isSelected: store.selectedSection == .developer
                ) { store.selectedSection = .developer }
                }
#endif
            }
            .padding(.horizontal, 14)

            HStack {
                Text(store.workspaceMode == .chat ? "INDEX — CHATS" : "INDEX — PROJECTS")
                    .font(.harness(size: 11, weight: .light))
                    .tracking(3.5)
                    .foregroundStyle(FactoryDesign.muted)
                Spacer()
                Button {
                    if store.workspaceMode == .chat { store.startNewChat() } else { store.isShowingNewProject = true }
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.plain)
                .help(store.workspaceMode == .chat ? "新しいチャット" : "新規プロジェクト")
                .accessibilityIdentifier(HarnessAccessibilityID.sidebarNewProject)
            }
            .padding(.horizontal, 16)

            ScrollView {
                VStack(spacing: 5) {
                    ForEach(store.modeRecords.filter {
                        searchText.isEmpty || $0.project.name.localizedCaseInsensitiveContains(searchText)
                    }) { record in
                        ProjectSidebarRow(
                            record: record,
                            isSelected: store.library.selectedProjectID == record.id
                                && store.selectedSection == .home
                        ) {
                            store.selectProject(record.id)
                        } onDelete: {
                            store.deleteFromSidebar(record.id)
                        }
                    }

                    SidebarTrashSection(store: store)

                    if store.modeRecords.isEmpty {
                        Text(store.workspaceMode == .chat ? "チャットはありません(+ で始めます)" : "プロジェクトはありません")
                            .font(.harness(.caption))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer()

            HStack(spacing: 8) {
                Circle()
                    .fill(store.hasConfiguredModel ? .green : .orange)
                    .frame(width: 8, height: 8)
                Text(store.hasConfiguredModel || store.project.selectedModel != nil ? "AI" : "AI 未接続")
                    .font(.harness(.caption))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onAppearance) {
                    Image(systemName: "paintpalette")
                }
                .buttonStyle(.plain)
                .help("カラーと外観")
                .accessibilityIdentifier(HarnessAccessibilityID.sidebarAppearance)
                Button {
                    store.isShowingModelManager = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(HarnessAccessibilityID.sidebarModelManager)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .overlay(alignment: .top) { Rectangle().fill(FactoryDesign.faint).frame(height: 1) }
        }
        .background(FactoryDesign.black)
    }
}

private struct HarnessBrandIcon: View {
    var body: some View {
        FactoryLogoView(height: 38)
            .accessibilityHidden(true)
    }
}

private struct SidebarButton: View {
    let title: String
    let systemImage: String
    let accessibilityID: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title.uppercased())
                    .tracking(2.4)
                Spacer()
            }
            .font(.harness(size: 12, weight: .light))
            .foregroundStyle(isSelected ? Color.black : Color(white: 0.56))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(isSelected ? Color.white : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID)
        .hoverGrainShake()
        .sandCrumble()
    }
}

import HarnessCore
import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var store: WorkspaceStore
    @State private var works = WorksModel()
    @AppStorage(StudioLayout.inspectorKey) private var isInspectorVisible = false
    @AppStorage(StudioLayout.sidebarKey) private var isSidebarVisible = true

    var body: some View {
        VStack(spacing: 0) {
            ShellTopBar(isSidebarVisible: $isSidebarVisible)
            if let work = works.work(works.openID) {
                WorkPreview(store: store, works: works, work: work)
            } else {
                workspace
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(HarnessAccessibilityID.root)
        .sheet(isPresented: $store.isShowingNewProject) {
            NewProjectView(store: store)
        }
        .overlay(alignment: .topTrailing) {
            if let notice = store.notice {
                WorkspaceNoticeBanner(notice: notice, onDismiss: store.dismissNotice)
                    .frame(maxWidth: 400)
                    .padding(.top, 62).padding(.trailing, 30)   // beside the title, not over it
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.notice)
        .alert("確認", isPresented: consentBinding, presenting: store.pendingConsent) { pending in
            Button("続ける") { works.consentGiven(pending, in: store) }
            Button("やめる", role: .cancel) { store.pendingConsent = nil }
        } message: { Text($0.reason) }
        .task { store.monitorSelectedSourceIfNeeded(minimumInterval: 0) }
        .task(id: works.key(for: store)) { works.refresh(from: store) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.monitorSelectedSourceIfNeeded()
                works.recheck()
            }
        }
        // Both were sheets; they are screens of the menu now, and what opens them from elsewhere leads there.
        .onChange(of: store.isShowingModelManager, initial: true) { _, isShowing in
            if isShowing { store.selectedSection = .models; store.isShowingModelManager = false }
        }
        .onChange(of: store.isShowingComputerOperator, initial: true) { _, isShowing in
            if isShowing { store.selectedSection = .agents; store.isShowingComputerOperator = false }
        }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            if isSidebarVisible {
                SidebarView(store: store, works: works).frame(width: 252)
            }
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(FactoryStage(store: store))
                .zIndex(1)
            if isInspectorVisible, store.workspaceMode != .chat, store.selectedSection == .home, showsStudio {
                Rectangle().fill(FactoryDesign.hairline).frame(width: 1)
                ActivityInspectorView(store: store).frame(width: 272)
            }
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch store.selectedSection {
        case .home:
            if showsStudio { StudioView(store: store) } else { EmptyProjectView(store: store) }
        case .projects: ProjectLibraryView(store: store)
        case .images: ImagesView(store: store, works: works)
        case .film: FilmView(store: store, works: works)
        case .agents: AgentsView(store: store, agent: AgentStore.shared, works: works)
        case .models: ModelManagerView(store: store)
        case .apps: AppleAppLibraryView(store: store)
        case .agent: AgentView(agent: AgentStore.shared, onInstallRemoteApp: { store.selectedSection = .apps })
        case .settings: SettingsView(store: store)
        case .voices: VoiceLibraryView(store: store)
        case .training: TrainingView()
        case .developer: DogfoodShadowView(sourcePath: store.library.selectedRecord?.sourceLocation)
        }
    }

    private var showsStudio: Bool { store.hasSelectedProject && store.selectedProjectIsInMode }

    private var consentBinding: Binding<Bool> {
        Binding(get: { store.pendingConsent != nil }, set: { if !$0 { store.pendingConsent = nil } })
    }
}

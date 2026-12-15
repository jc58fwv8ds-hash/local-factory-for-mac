import HarnessCore
import SwiftUI

struct StudioView: View {
    @Bindable var store: WorkspaceStore
    @State private var isShowingWorkPlanEditor = false
    @State var isShowingPreview = false
    @State var isShowingConventions = false
    @State var isShowingSchedules = false
    @AppStorage(StudioLayout.sidebarKey) var isSidebarVisible = true
    @AppStorage(StudioLayout.inspectorKey) var isInspectorVisible = false

    var body: some View {
        VStack(spacing: 0) {
            if store.workspaceMode != .chat {
                projectHead
            } else {
                topBar
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ConversationView(store: store, onEditPlan: { isShowingWorkPlanEditor = true })
                        Color.clear.frame(height: 1).id(StudioLayout.bottomID)
                    }
                    .frame(maxWidth: StudioLayout.chatWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 10)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: store.project.conversation.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(StudioLayout.bottomID, anchor: .bottom) }
                }
                .onChange(of: store.streamingResponse) { _, _ in
                    proxy.scrollTo(StudioLayout.bottomID, anchor: .bottom)
                }
            }

            CommandComposer(store: store)
                .frame(maxWidth: StudioLayout.chatWidth)
                .frame(maxWidth: .infinity)
        }
        .background(FactoryStageBackground())
        .orbitingLight(active: isWorking)
        .sheet(isPresented: $isShowingWorkPlanEditor) {
            WorkPlanEditorView(store: store)
        }
    }

    /// Running vs. waiting-for-decision, from the store's existing state (ProductionStatusBar).
    var productionState: ProductionState {
        ProductionState.derive(
            isGenerating: store.isGeneratingSelectedProject,
            runningChanges: store.chatChanges.values.filter { $0.status == .running }.count,
            readyChanges: store.chatChanges.values.filter { $0.status == .ready }.count,
            approvalWaiting: store.activeApprovalQueue != nil,
            needsAttentionItems: store.project.workItems.filter { $0.status == .needsAttention }.count,
            workItems: store.project.workItems)
    }

    /// The orbiting light runs while anything is being made: a reply, a chat change,
    /// or any model/media job the inference indicator is tracking (file edits and
    /// validation included — the first cut only watched chat, so it stayed dark
    /// through most real work).
    private var isWorking: Bool {
        store.isGeneratingSelectedProject
            || store.chatChanges.values.contains { $0.status == .running }
            || InferenceIndicator.shared.isActive
    }

    /// The project's conventions (backlog #12): sent with every code-change instruction; each can be removed.
    var conventionList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("このプロジェクトの約束ごと").font(.harness(.headline))
            Text("修正を頼むたびに、AI への指示に添えます。違っていれば消してください。")
                .font(.harness(.caption)).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(store.project.conventions ?? [], id: \.self) { convention in
                        HStack(alignment: .top) {
                            Text(convention).font(.harness(.caption)).textSelection(.enabled)
                            Spacer()
                            Button { store.forgetConvention(convention) } label: { Image(systemName: "xmark.circle") }
                                .buttonStyle(.borderless)
                                .help("この約束ごとを消す")
                        }
                    }
                }
            }
        }
        .padding(16)
        .popupSurface(width: 420, maxHeight: 320)
    }

    var scheduleList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("予約した指示").font(.harness(.headline))
            Text("時間になると案をカードで出します。ファイルが変わるのは「適用する」を押したときだけです。")
                .font(.harness(.caption)).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.scheduledInstructions) { booking in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(booking.schedule.description).font(.harness(.caption)).bold()
                                Text(booking.instruction).font(.harness(.caption)).textSelection(.enabled)
                                if let next = booking.nextRun(after: max(Date(), booking.lastRun ?? booking.created)) {
                                    Text("次回 \(next.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.harness(.caption)).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button { store.cancelScheduledInstruction(booking.id) } label: { Image(systemName: "xmark.circle") }
                                .buttonStyle(.borderless)
                                .help("この予約を取り消す")
                        }
                    }
                }
            }
        }
        .padding(16)
        .popupSurface(width: 420, maxHeight: 320)
    }


    /// Chat mode's slim bar. Code mode's controls live in the project head.
    private var topBar: some View {
        HStack(spacing: 10) {
            Button { isSidebarVisible.toggle() } label: { Image(systemName: "sidebar.left") }
                .buttonStyle(.borderless)
                .foregroundStyle(FactoryDesign.muted)
                .help(isSidebarVisible ? "サイドバーを閉じる" : "サイドバーを開く")
            if !isSidebarVisible || isWorking {
                FactoryLogoView(isWorking: isWorking, height: 34)
                    .help(isWorking ? "処理中" : "Local Factory")
            }
            Text(store.project.name).font(.harness(size: 15, weight: .light)).lineLimit(1)
            Spacer(minLength: 12)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.hairline).frame(height: 1) }
    }

    func symbol(for platform: TargetPlatform) -> String {
        switch platform {
        case .macOS: "macbook"
        case .iPhone: "iphone"
        case .appleWatch: "applewatch"
        case .web: "globe"
        }
    }
}

/// Layout of the chat-centered project screen (2026-10-08).
enum StudioLayout {
    static let sidebarKey = "ui.studio.sidebarVisible"
    static let inspectorKey = "ui.studio.inspectorVisible.v2" // v2: folded by default (mock Screen 01 has no right column)
    static let chatWidth: CGFloat = 1200
    static let bottomID = "studio.chat.bottom"
}

extension View {
    /// A pop-up's own surface (2026-11-05): opaque, so its text stays readable whatever the system's glass shows behind it,
    /// and no taller than its content: a two-line plan stood in a 460-point empty box.
    func popupSurface(width: CGFloat, maxHeight: CGFloat) -> some View {
        frame(width: width)
            .frame(idealHeight: maxHeight, maxHeight: maxHeight)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.black.ignoresSafeArea())
    }
}

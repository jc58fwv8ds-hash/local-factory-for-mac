import HarnessCore
import SwiftUI

struct StudioView: View {
    @Bindable var store: WorkspaceStore
    @State private var isShowingWorkPlanEditor = false
    @State var isShowingPreview = false
    @State var isShowingConventions = false
    @State var isShowingSchedules = false

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if store.workspaceMode == .chat { chatHead } else { projectHead }
            }
            .padding(.horizontal, 30).padding(.top, 30)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ConversationView(store: store, onEditPlan: { isShowingWorkPlanEditor = true })
                        Color.clear.frame(height: 1).id(StudioLayout.bottomID)
                    }
                    .frame(maxWidth: StudioLayout.chatWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 30)
                    .padding(.top, 10).padding(.bottom, 4)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: store.project.conversation.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(StudioLayout.bottomID, anchor: .bottom) }
                }
                .onChange(of: store.isGeneratingSelectedProject) { _, _ in
                    proxy.scrollTo(StudioLayout.bottomID, anchor: .bottom)
                }
                .onChange(of: store.streamingResponse) { _, _ in
                    proxy.scrollTo(StudioLayout.bottomID, anchor: .bottom)
                }
            }

            CommandComposer(store: store)
                .frame(maxWidth: StudioLayout.chatWidth)
                .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $isShowingWorkPlanEditor) {
            WorkPlanEditorView(store: store)
        }
        .sheet(isPresented: $isShowingPreview) {
            SimulatorView(provider: store.simulatorProvider)
        }
    }

    /// Running vs. waiting-for-decision, from the store's existing state (ProductionState).
    var productionState: ProductionState {
        ProductionState.derive(
            isGenerating: store.isGeneratingSelectedProject,
            runningChanges: store.chatChanges.values.filter { $0.status == .running }.count,
            readyChanges: store.chatChanges.values.filter { $0.status == .ready }.count,
            approvalWaiting: store.activeApprovalQueue != nil,
            needsAttentionItems: store.project.workItems.filter { $0.status == .needsAttention }.count,
            workItems: store.project.workItems)
    }

    /// The project's conventions (backlog #12): sent with every code-change instruction; each can be removed.
    var conventionList: some View {
        StudioNoteList(title: "約束ごと", note: "修正を頼むたびに、AI への指示に添えます。違っていれば消してください。") {
            ForEach(store.project.conventions ?? [], id: \.self) { convention in
                StudioNoteLine(remove: "この約束ごとを消す") { store.forgetConvention(convention) } content: {
                    Text(convention)
                }
            }
        }
    }

    var scheduleList: some View {
        StudioNoteList(title: "予約した指示",
                       note: "時間になると案をカードで出します。ファイルが変わるのは「適用する」を押したときだけです。") {
            ForEach(store.scheduledInstructions) { booking in
                StudioNoteLine(remove: "この予約を取り消す") { store.cancelScheduledInstruction(booking.id) } content: {
                    Text(booking.schedule.description).foregroundStyle(.white)
                    Text(booking.instruction)
                    if let next = booking.nextRun(after: max(Date(), booking.lastRun ?? booking.created)) {
                        Text("次回 \(next.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(FactoryDesign.dim)
                    }
                }
            }
        }
    }
}

/// The two short lists that open from the head: what is remembered, each with a way to remove it.
private struct StudioNoteList<Content: View>: View {
    let title: String
    let note: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).factoryLabel()
            Text(note).font(.harness(size: 11)).lineSpacing(5).foregroundStyle(FactoryDesign.caption)
                .padding(.top, 8).padding(.bottom, 12)
            ScrollView { VStack(alignment: .leading, spacing: 0) { content } }
        }
        .padding(20)
        .popupSurface(width: 420, maxHeight: 320)
    }
}

private struct StudioNoteLine<Content: View>: View {
    let remove: String
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) { content }
                .font(.harness(size: 12.5)).foregroundStyle(FactoryDesign.rowText).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("消す", action: action).buttonStyle(.factoryLink(FactoryDesign.quiet)).help(remove).accessibilityLabel(remove)
        }
        .padding(.vertical, 6)
        .factoryLine(.top)
    }
}

/// Layout of the chat-centered project screen (2026-10-08).
enum StudioLayout {
    static let sidebarKey = "ui.shell.leftColumnVisible"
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
            .background(FactoryDesign.black.ignoresSafeArea())
    }
}

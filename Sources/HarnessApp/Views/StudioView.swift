import HarnessCore
import SwiftUI

struct StudioView: View {
    @Bindable var store: WorkspaceStore
    @State private var isShowingWorkPlanEditor = false
    @State private var isShowingWorkPlan = false
    @State private var isShowingPreview = false
    @State private var isShowingConventions = false
    @State private var isShowingSchedules = false
    @AppStorage(StudioLayout.sidebarKey) private var isSidebarVisible = true
    @AppStorage(StudioLayout.inspectorKey) private var isInspectorVisible = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if store.workspaceMode != .chat {
                projectHead
                ProductionStatusBar(state: productionState)
            }
            Divider().opacity(0.55)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ConversationView(store: store)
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

            Divider().opacity(0.65)
            CommandComposer(store: store)
                .frame(maxWidth: StudioLayout.chatWidth + 48)
                .frame(maxWidth: .infinity)
        }
        .background(Color.black)
        .orbitingLight(active: isWorking)
        .sheet(isPresented: $isShowingWorkPlanEditor) {
            WorkPlanEditorView(store: store)
        }
    }

    /// Running vs. waiting-for-decision, from the store's existing state (ProductionStatusBar).
    private var productionState: ProductionState {
        ProductionState.derive(
            isGenerating: store.isGeneratingSelectedProject,
            runningChanges: store.chatChanges.values.filter { $0.status == .running }.count,
            readyChanges: store.chatChanges.values.filter { $0.status == .ready }.count,
            approvalWaiting: store.activeApprovalQueue != nil,
            needsAttentionItems: store.project.workItems.filter { $0.status == .needsAttention }.count,
            workItems: store.project.workItems)
    }

    /// The logo's smoke rises while a reply is generated or a chat change is being made.
    private var isWorking: Bool {
        store.isGeneratingSelectedProject || store.chatChanges.values.contains { $0.status == .running }
    }

    /// The project's conventions (backlog #12): sent with every code-change instruction; each can be removed.
    private var conventionList: some View {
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

    private var scheduleList: some View {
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


    /// Mock v2 project head: eyebrow, large light title, one sub line, 4-cell loop.
    private var projectHead: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("PROJECT — \(store.project.stage.rawValue.uppercased())")
                .font(.system(size: 11, weight: .light)).tracking(3.2)
                .foregroundStyle(FactoryDesign.muted)
            Text(store.project.name)
                .font(.system(size: 33, weight: .ultraLight)).tracking(1.5)
                .foregroundStyle(Color(white: 0.95)).lineLimit(1)
                .padding(.top, 10)
            Text(((store.project.selectedModel?.displayName).map { "\($0) ／ " } ?? "") + store.project.summary)
                .font(.system(size: 12.5, weight: .light))
                .foregroundStyle(FactoryDesign.dim).lineLimit(1)
                .padding(.top, 9)
            HStack(spacing: 0) {
                loopCell("01", "指示", state: 0)
                loopCell("02", "制作", state: 1)
                loopCell("03", "検証", state: 2)
                loopCell("04", "完成", state: 3)
            }
            .overlay(alignment: .top) { Rectangle().fill(FactoryDesign.hairline).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(FactoryDesign.hairline).frame(height: 1) }
            .padding(.top, 28)
        }
        .padding(.horizontal, 30)
        .padding(.top, 26)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black)
    }

    private func loopCell(_ number: String, _ title: String, state: Int) -> some View {
        let current = productionState.phase == .working ? 1 : (store.project.progress >= 1 ? 3 : 0)
        return VStack(alignment: .leading, spacing: 6) {
            Text(number)
                .font(.system(size: 11, weight: .light)).tracking(3)
                .foregroundStyle(state == current ? FactoryDesign.live : FactoryDesign.muted)
            Text(title)
                .font(.system(size: 13, weight: .light)).tracking(1.8)
                .foregroundStyle(state == current ? Color.white : Color(white: 0.55))
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) {
            if state > 0 { Rectangle().fill(FactoryDesign.faint).frame(width: 1) }
        }
    }

    /// Controls row: name, summary, stage, targets, and the panels that open on demand.
    private var topBar: some View {
        HStack(spacing: 10) {
            Button { isSidebarVisible.toggle() } label: { Image(systemName: "sidebar.left") }
                .buttonStyle(.borderless)
                .help(isSidebarVisible ? "サイドバーを閉じる" : "サイドバーを開く")
            // The sidebar shows the logo with the name; the bar shows it (with its smoke while working) when the sidebar is closed.
            if !isSidebarVisible || isWorking {
                FactoryLogoView(isWorking: isWorking, height: 34)
                    .help(isWorking ? "処理中" : "Local Factory")
            }
            if store.workspaceMode == .chat {
                Text(store.project.name).font(.system(size: 15, weight: .light)).lineLimit(1)
            }
            Spacer(minLength: 12)
            if store.workspaceMode != .chat {
            Text(store.project.stage.rawValue)
                .font(.harness(.caption, weight: .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(white: 0.035), in: Rectangle())
            ForEach(store.project.targets) { target in
                Image(systemName: symbol(for: target))
                    .foregroundStyle(.secondary)
                    .help(target.rawValue)
            }
            if let conventions = store.project.conventions, !conventions.isEmpty {
                Button { isShowingConventions.toggle() } label: { Label("約束ごと \(conventions.count)", systemImage: "list.bullet.rectangle") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("例の確認で「違う」と答えたときに覚えた、このプロジェクトの決まり")
                    .popover(isPresented: $isShowingConventions, arrowEdge: .bottom) { conventionList }
            }
            if !store.scheduledInstructions.isEmpty {
                Button { isShowingSchedules.toggle() } label: { Label("予約 \(store.scheduledInstructions.count)", systemImage: "clock") }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("「毎朝8時に…」のように頼んで予約した指示")
                    .popover(isPresented: $isShowingSchedules, arrowEdge: .bottom) { scheduleList }
            }
            Button { isShowingWorkPlan.toggle() } label: {
                Label("作業計画 \(Int(store.project.progress * 100))%", systemImage: "checklist")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $isShowingWorkPlan, arrowEdge: .bottom) {
                ScrollView { workPlan.padding(16) }.popupSurface(width: 420, maxHeight: 460)
            }
            Button { isShowingPreview.toggle() } label: { Label("プレビュー", systemImage: "eye") }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $isShowingPreview, arrowEdge: .bottom) {
                    ScrollView { ProductPreview().padding(16) }.popupSurface(width: 460, maxHeight: 420)
                }
            Button { store.openComputerOperator() } label: { Image(systemName: "desktopcomputer.and.macbook") }
                .buttonStyle(.borderless)
                .help("Computer")
                .accessibilityIdentifier(HarnessAccessibilityID.computerOperatorOpen)
            Button { isInspectorVisible.toggle() } label: { Image(systemName: "sidebar.right") }
                .buttonStyle(.borderless)
                .help(isInspectorVisible ? "詳細パネルを閉じる" : "詳細パネルを開く")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var workPlan: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("現在の制作計画")
                    .font(.harness(.headline))
                Spacer()
                Button {
                    isShowingWorkPlanEditor = true
                } label: {
                    Label("編集", systemImage: "pencil")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.isGeneratingSelectedProject)
                Text("\(Int(store.project.progress * 100))%")
                    .font(.harness(.subheadline, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(store.project.workItems.enumerated()), id: \.element.id) { index, item in
                    WorkItemRow(item: item)
                    if index < store.project.workItems.count - 1 {
                        Divider().padding(.leading, 43)
                    }
                }
            }
            .background(.background.opacity(0.7), in: Rectangle())
            .overlay(Rectangle().stroke(.quaternary))
        }
    }

    private func symbol(for platform: TargetPlatform) -> String {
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
    static let inspectorKey = "ui.studio.inspectorVisible"
    static let chatWidth: CGFloat = 760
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

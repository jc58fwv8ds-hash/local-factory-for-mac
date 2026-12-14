import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

/// The agent screen (2026-11-02): a conversation in which the user asks for things to be done on this Mac (apps, Safari,
/// web search); the agent's actions, its questions and the approvals it waits for appear in the same list.
/// Production commands arrive via AgentWire and are shown in the 制作指示 tab.
struct AgentView: View {
    @Bindable var agent: AgentStore
    @Bindable var link: AgentRemoteLink = .shared
    @State private var selectedTab = 0
    @State private var showingProjectList = false
    @State private var showingFolderPicker = false
    @State private var selectedProductionCard: ProductionCard?
    var onInstallRemoteApp: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("", selection: $selectedTab) {
                Text("エージェント").tag(0)
                Text("会話").tag(1)
                Text("制作指示").tag(2)
                Text("制作").tag(3)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20).padding(.vertical, 6)
            Divider()
            switch selectedTab {
            case 2: productionTab
            case 3: productionCardListTab
            default: conversationTab
            }
        }
        .onAppear { if link.devices.isEmpty { selectedTab = 2 } }
        .sheet(isPresented: $showingProjectList) {
            ProjectListView(store: agent, onSelect: { id in
                agent.activeProject = agent.projectList.first { $0.id == id }
                showingProjectList = false
            })
        }
        .fileImporter(
            isPresented: $showingFolderPicker,
            allowedContentTypes: [.directory],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                agent.selectProject(id: url.path)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text("エージェント").font(.harness(.title2, weight: .bold))
                if let project = agent.activeProject {
                    Text(project.name).font(.harness(.caption)).foregroundStyle(.secondary)
                }
            }
            Button { showingProjectList = true } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .help("プロジェクトを選択")
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                status(agent.hasAccessibilityPermission, "画面の操作", "システム設定 > プライバシーとセキュリティ > アクセシビリティ で許可が要ります")
                status(agent.searchInstalled, "手元の検索(RustXNG)", "未導入: 検索は Safari で開いて読みます")
                connectionBanner
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    @ViewBuilder
    private var connectionBanner: some View {
        if link.connectedCount > 0 {
            Label("iPhone 接続中(\(link.connectedCount))", systemImage: "iphone.radiowaves.left.and.right")
                .font(.harness(.caption, weight: .semibold))
                .foregroundStyle(.green)
        } else {
            Label("iPhone 未接続", systemImage: "iphone.radiowaves.left.and.right.slash")
                .font(.harness(.caption, weight: .semibold))
                .foregroundStyle(.orange)
        }
    }

    private func selectProject(_ project: ProjectInfo) {
        agent.selectProject(id: project.id)
    }

    private func status(_ ok: Bool, _ title: String, _ help: String) -> some View {
        Label(title, systemImage: ok ? "checkmark.circle" : "exclamationmark.triangle")
            .font(.harness(.caption, weight: .semibold))
            .foregroundStyle(ok ? .green : .orange)
            .help(ok ? title : help)
    }

    // MARK: - Conversation Tab

    @ViewBuilder
    private var conversationTab: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if agent.entries.isEmpty { emptyState }
                    ForEach(agent.entries) { entry in
                        row(entry).id(entry.id)
                    }
                }
                .padding(20)
                .frame(maxWidth: 820, alignment: .leading)
            }
            .onChange(of: agent.entries.count) {
                if let last = agent.entries.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
            }
        }
        if agent.isRunning, let start = agent.startedAt {
            RemainingTimeLabel(kind: "agent", startedAt: start).padding(.horizontal, 20).padding(.vertical, 6)
        }
        if let approval = agent.pendingApproval { approvalCard(approval) }
        Divider()
        composer
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("頼めることの例").font(.harness(.headline))
            ForEach(["Safari で今日の東京の天気を調べて教えて", "メモに「買い物リスト」という新しいメモを作って、牛乳と卵を書いて",
                     "Swift の Observation について調べて、要点を 3 つにまとめて"], id: \.self) { example in
                Button(example) { agent.draft = example }.buttonStyle(.link)
            }
        }
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func row(_ entry: AgentEntry) -> some View {
        switch entry.kind {
        case .request:
            HStack {
                Spacer(minLength: 80)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(entry.text).font(.harness(.body)).textSelection(.enabled)
                    if entry.source == .remote { Text("遠隔から").font(.harness(.caption)).foregroundStyle(.secondary) }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            }
        case .step:
            Label {
                Text("\(entry.text) → \(entry.detail)").font(.harness(.caption)).foregroundStyle(.secondary).textSelection(.enabled)
            } icon: { Image(systemName: "cursorarrow.click.2").foregroundStyle(.secondary) }
        case .approval:
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("確認: \(entry.text)").font(.harness(.caption, weight: .semibold))
                    Text(entry.detail).font(.harness(.caption)).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "exclamationmark.shield").foregroundStyle(.orange) }
        case .question, .outcome:
            Text(entry.text).font(.harness(.body)).textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func approvalCard(_ approval: AgentStore.Approval) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("この操作をしてよいですか", systemImage: "exclamationmark.shield").font(.harness(.subheadline, weight: .semibold))
            Text(approval.action).font(.harness(.body))
            Text(approval.reason).font(.harness(.caption)).foregroundStyle(.secondary)
            HStack {
                Button("する") { agent.handle(.approve(approval.id, true)) }.buttonStyle(.borderedProminent)
                Button("しない(止める)") { agent.handle(.approve(approval.id, false)) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Mac でしてほしいことを書いてください", text: $agent.draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(1...5)
                .onSubmit { agent.send() }
            if agent.isRunning {
                Button("止める") { agent.handle(.interrupt) }
            } else {
                Button("送る") { agent.send() }
                    .buttonStyle(.borderedProminent)
                    .disabled(agent.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Menu {
                    Button("会話を消す", role: .destructive) { agent.clear() }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).frame(width: 30)
            }
        }
        .padding(14)
    }

    // MARK: - Production Card List Tab

    private var productionCardListTab: some View {
        NavigationStack {
            List(agent.productionCards) { card in
                NavigationLink(value: card) {
                    HStack(spacing: 10) {
                        Image(systemName: ProductionCardKindIcon.symbol(for: card.kind))
                            .foregroundStyle(.secondary)
                        Text(card.title).font(.harness(.body)).lineLimit(2)
                    }
                }
            }
            .navigationDestination(for: ProductionCard.self) { card in
                ProductionCardDetailView(card: card)
            }
            .overlay {
                if agent.productionCards.isEmpty {
                    Text("制作カードはまだありません").font(.harness(.subheadline)).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Production Tab

    private var productionTab: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if link.connectedCount == 0 {
                    AgentRemoteCard(link: link, onInstallApp: onInstallRemoteApp)
                        .padding(.bottom, 8)
                }
                if agent.productionCards.isEmpty {
                    Text("制作指示はまだありません").font(.harness(.subheadline)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach(agent.productionCards) { card in
                    productionCardView(card)
                }
            }
            .padding(20)
            .frame(maxWidth: 820, alignment: .leading)
        }
    }

    @ViewBuilder
    private func productionCardView(_ card: ProductionCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: ProductionCardKindIcon.symbol(for: card.kind))
                    .foregroundStyle(ProductionCardKindIcon.tint(for: card.kind))
                Text(card.title).font(.harness(.caption, weight: .semibold))
            }
            ProductionCardDetailView(card: card)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
    }
}

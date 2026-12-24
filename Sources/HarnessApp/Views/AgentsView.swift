import HarnessCore
import HarnessWire
import SwiftUI

/// What acts on this Mac: ask for something, see what runs, answer what waits, look back (mock Screen 05). The mock's
/// picture of the current screen, a correction while it runs and a reason for sending back need the agents to report
/// or accept them; they do not, so nothing of that is drawn here.
struct AgentsView: View {
    @Bindable var store: WorkspaceStore
    @Bindable var agent: AgentStore
    @Bindable var works: WorksModel
    @AppStorage("harness.agents.chosen") private var chosen = FactoryAgent.mac
    @State private var openSessions: Set<UUID> = []
    @State private var isClearing = false

    private var sessions: [AgentSession] { AgentSession.sessions(in: agent.entries) }
    private var running: [FactoryAgent] { FactoryAgent.allCases.filter { $0.isRunning(in: store, agent: agent) } }

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Agents — In Session", title: "Agents", sub: "\(modelName) ／ 承認が要るのは不可逆な操作だけ")
            FactoryGenerationBar(prompt: "エージェントに頼みたいことを書く", text: draft, button: "指示する →", isEnabled: blocker == nil, submit: submit) {
                FactoryChoice(label: "エージェント", options: FactoryAgent.allCases.map { ($0, $0.name) }, selection: $chosen)
            }
            .accessibilityIdentifier(HarnessAccessibilityID.computerOperatorInstruction)
            Text(serialLine).factoryCaption().padding(.top, 11).padding(.bottom, 2)
            if !agent.hasAccessibilityPermission {
                HStack(spacing: 14) {
                    Text("画面の操作には、macOS のアクセシビリティの許可が要ります。").font(.harness(size: 11)).foregroundStyle(FactoryDesign.failed)
                    Button("設定を開く") { store.computerOperator.openAccessibilitySettings() }
                }
            }
            if works.agentFilter != .history { current }
            if works.agentFilter == .all { roster }
            if works.agentFilter == .all || works.agentFilter == .history { history }
        }
        .onAppear { store.computerOperator.restore(project: store.project) }
        .onChange(of: store.project.id) { store.computerOperator.restore(project: store.project) }
        .confirmationDialog("エージェントの履歴を消しますか？", isPresented: $isClearing) {
            Button("消す", role: .destructive) { agent.clear() }
            Button("やめる", role: .cancel) {}
        } message: { Text("この Mac に残っている会話の記録を消します。元に戻せません。") }
    }

    // MARK: - Asking

    private var draft: Binding<String> {
        switch chosen {
        case .mac: $agent.draft
        case .planned: Bindable(store.computerOperator).instruction
        case .stepwise: Bindable(store.computerUse).goal
        }
    }

    private var modelName: String {
        (chosen == .mac ? AgentStore.agentModel.displayName : store.effectiveModel?.displayName) ?? "モデル未選択"
    }

    /// Why nothing can be asked now.
    private var blocker: String? {
        if chosen.isRunning(in: store, agent: agent) { return "\(chosen.name)は実行中です。終わってから次を頼めます。" }
        switch chosen {
        case .mac: return nil
        case .planned:
            if store.effectiveModel == nil { return "先にモデルを選んでください。" }
            return store.interactionBlocker(for: .prepareComputerOperation).map { _ in "ほかの作業が終わると頼めます。" }
        case .stepwise: return store.project.selectedModel == nil ? "先にプロジェクトのモデルを選んでください。" : nil
        }
    }

    private var serialLine: String {
        if let first = running.first { return "実行は直列 — \(first.name) がモデルを使用中 ／ ほかの依頼は待ち" }
        return blocker ?? "実行は直列 — いま動いているエージェントはありません"
    }

    private func submit() {
        guard blocker == nil else { return }
        switch chosen {
        case .mac: agent.send()
        case .planned: store.makeComputerOperatorPlan()
        case .stepwise:
            if let model = store.project.selectedModel { store.computerUse.start(model: model, provider: store.inferenceProvider) }
        }
    }

    // MARK: - Now

    @ViewBuilder private var current: some View {
        if agent.isRunning, let session = sessions.last {
            VStack(alignment: .leading, spacing: 10) {
                Text("MAC エージェント — WORKING").factoryLabel(tracking: 2.9)
                Text(session.request.text).factoryBody()
                if let step = session.steps.last {
                    FactorySteps(steps: [(name: step.text, isReached: true)], note: "Step \(session.steps.count)")
                } else {
                    FactorySteps(steps: [(name: "はじめの操作を決めています", isReached: true)])
                }
                if let start = agent.startedAt { RemainingTimeLabel(kind: "agent", startedAt: start) }
                FactoryLinks {
                    Button(openSessions.contains(session.id) ? "閉じる" : "詳細") { toggle(session) }
                    Button("止める") { agent.handle(.interrupt) }
                }
                if openSessions.contains(session.id) { AgentSessionLog(session: session) }
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .factoryLine(.bottom)
        }
        if let approval = agent.pendingApproval {
            AgentApproval(agent: FactoryAgent.mac.name, action: approval.action, reason: approval.reason,
                          since: agent.entries.last { $0.kind == .approval }?.date) { agent.handle(.approve(approval.id, $0)) }
        }
        ComputerOperatorView(store: store)
        if works.agentFilter == .asking, !FactoryAgent.allCases.contains(where: { $0.isAsking(in: store, agent: agent) }) {
            Text("承認を待っている操作はありません。").factoryBody(dim: true).padding(.vertical, 20)
        }
        if works.agentFilter == .running, running.isEmpty {
            Text("いま動いているエージェントはありません。").factoryBody(dim: true).padding(.vertical, 20)
        }
    }

    // MARK: - All agents

    private var roster: some View {
        VStack(spacing: 0) {
            ForEach(FactoryAgent.allCases) { kind in
                AgentRow(title: kind.name, live: kind.isRunning(in: store, agent: agent) ? "実行中" : nil, lines: [kind.work, kind.permission]) {
                    if kind.isRunning(in: store, agent: agent) {
                        Button("止める") { kind.stop(in: store, agent: agent) }
                    } else {
                        Button(chosen == kind ? "上の欄で指示する" : "指示する") { chosen = kind }.disabled(chosen == kind)
                    }
                }
            }
            AgentRow(title: "承認の受け皿", lines: ["AgentWire ／ Mac と iPhone のどちらからでも承認できる",
                                                 AgentRemoteLink.shared.connectedCount > 0 ? "iPhone 接続済み" : "iPhone 未接続"]) {
                Button("設定") { store.selectedSection = .agent }
            }
        }
        .padding(.top, 10)
    }

    // MARK: - History

    @ViewBuilder private var history: some View {
        let past = Array((agent.isRunning ? sessions.dropLast() : sessions[...]).reversed())
        ForEach(works.agentFilter == .history ? past : Array(past.prefix(1))) { session in
            AgentRow(title: works.agentFilter == .history ? session.request.text : "前回のセッション",
                     lines: [works.agentFilter == .history ? nil : session.request.text, session.meta].compactMap { $0 }) {
                // 「前回のセッション」の1件だけは、続きとして自分で送る（AgentGoal.compose が前回の結果を文に足す）。
                // 履歴の一覧にある、ほかの終わったセッションは、書き足すだけで送らない（2026-12-24、GUI差異 I7）。
                Button(works.agentFilter == .history ? "もう一度頼む" : "再開") {
                    chosen = .mac
                    agent.draft = session.request.text
                    if works.agentFilter != .history, !FactoryAgent.mac.isRunning(in: store, agent: agent) { agent.send() }
                }
                Button(openSessions.contains(session.id) ? "閉じる" : "ログを見る") { toggle(session) }
            }
            if openSessions.contains(session.id) { AgentSessionLog(session: session).padding(.leading, 18).padding(.bottom, 14) }
        }
        if works.agentFilter == .history {
            if past.isEmpty {
                Text("終わったセッションはまだありません。").factoryBody(dim: true).padding(.vertical, 20)
            } else {
                FactoryLinks { Button("履歴を消す") { isClearing = true }.buttonStyle(.factoryLink(FactoryDesign.quiet)).disabled(agent.isRunning) }
                    .padding(.top, 10)
            }
        }
    }

    private func toggle(_ session: AgentSession) {
        if openSessions.remove(session.id) == nil { openSessions.insert(session.id) }
    }
}

/// An agent, or something that is over: a name, two lines about it, what can be done.
struct AgentRow<Links: View>: View {
    let title: String
    var live: String?
    let lines: [String]
    @ViewBuilder let links: Links

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 12) {
                Text(title).font(.harness(size: 13.5)).foregroundStyle(FactoryDesign.action).lineLimit(2)
                if let live { Text("● \(live)").font(.harness(size: 11)).foregroundStyle(FactoryDesign.live).liveGlow() }
            }
            ForEach(lines, id: \.self) { Text($0).factoryCaption() }
            HStack(spacing: 20) { links }.padding(.leading, -2).padding(.top, 2)
        }
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .rowHover()
        .factoryLine(.bottom)
    }
}

/// Every step of a session and how it ended.
struct AgentSessionLog: View {
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(session.entries.enumerated()), id: \.element.id) { index, entry in
                switch entry.kind {
                case .step:
                    FactoryIndexLine(number: String(format: "%02d", index + 1), title: "\(entry.text) → \(entry.detail)")
                case .approval:
                    FactoryIndexLine(number: String(format: "%02d", index + 1), title: "\(entry.text)（\(entry.detail)）", state: "承認")
                case .request, .question, .outcome:
                    Text(entry.text).factoryBody().textSelection(.enabled).padding(.vertical, 12)
                }
            }
            if session.entries.isEmpty { Text("記録はまだありません。").factoryCaption() }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }
}

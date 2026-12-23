import HarnessCore
import HarnessWire
import SwiftUI

/// The three things of the App that act on this Mac by themselves. They were on two screens and a sheet before.
enum FactoryAgent: String, CaseIterable, Identifiable {
    /// Requests from the Mac or the iPhone; apps, Safari, web search.
    case mac
    /// Makes a plan first; nothing happens before the plan is approved.
    case planned
    /// The App in front, one step at a time.
    case stepwise

    var id: Self { self }

    var name: String {
        switch self {
        case .mac: "Mac エージェント"
        case .planned: "操作計画"
        case .stepwise: "一手ずつ操作（試験）"
        }
    }

    var work: String {
        switch self {
        case .mac: "アプリ・Safari・Web検索 ／ iPhone からも頼める"
        case .planned: "ビルドとテスト・Web検索・画面の読取と操作 ／ 先に計画を出す"
        case .stepwise: "前面のアプリの画面を読んで操作する"
        }
    }

    var permission: String {
        switch self {
        case .mac: "自律： 閲覧・入力まで ／ 承認： 取り消せない操作"
        case .planned: "自律： 計画を作るまで ／ 承認： 計画の実行 ／ 対象外： 削除・購入・公開・文字入力"
        case .stepwise: "自律： 閲覧・入力まで ／ 承認： 送信・購入・削除 ／ パスワードは入力しない"
        }
    }

    @MainActor func isRunning(in store: WorkspaceStore, agent: AgentStore) -> Bool {
        switch self {
        case .mac: agent.isRunning
        case .planned: store.computerOperator.isBusy
        case .stepwise: store.computerUse.isRunning
        }
    }

    /// Something of it cannot go on without the user.
    @MainActor func isAsking(in store: WorkspaceStore, agent: AgentStore) -> Bool {
        switch self {
        case .mac: agent.pendingApproval != nil
        case .planned: !store.computerOperator.isBusy && store.computerOperator.plan != nil && store.computerOperator.remainingStepCount > 0
        case .stepwise: store.computerUse.pendingApproval != nil
        }
    }

    @MainActor func stop(in store: WorkspaceStore, agent: AgentStore) {
        switch self {
        case .mac: agent.handle(.interrupt)
        case .planned: store.computerOperator.stop()
        case .stepwise: store.computerUse.stop()
        }
    }
}

/// One request of the kept conversation with what followed it, up to the next request.
struct AgentSession: Identifiable {
    let request: AgentEntry
    var entries: [AgentEntry] = []

    var id: UUID { request.id }
    var steps: [AgentEntry] { entries.filter { $0.kind == .step } }
    var approvals: Int { entries.count { $0.kind == .approval } }
    var answer: AgentEntry? { entries.last { $0.kind == .outcome || $0.kind == .question } }

    static func sessions(in entries: [AgentEntry]) -> [AgentSession] {
        var found: [AgentSession] = []
        for entry in entries {
            if entry.kind == .request { found.append(AgentSession(request: entry)) }
            else if !found.isEmpty { found[found.count - 1].entries.append(entry) }
        }
        return found
    }

    var meta: String {
        let end = switch answer?.kind {
        case .question: "あなたの返事待ち"
        case .outcome: "終了"
        default: "途中まで"
        }
        return [request.date.formatted(.relative(presentation: .named).locale(Locale(identifier: "ja_JP"))),
                request.source == .remote ? "iPhone から" : nil, "\(steps.count) 手",
                end + (approvals > 0 ? "（承認 \(approvals) 件）" : "")].compactMap { $0 }.joined(separator: " ／ ")
    }
}

/// The index of the Agents screen: everything, what runs, what waits for the user, what is over.
struct AgentIndex: View {
    @Bindable var store: WorkspaceStore
    @Bindable var works: WorksModel
    private var agent: AgentStore { .shared }

    var body: some View {
        let running = FactoryAgent.allCases.count { $0.isRunning(in: store, agent: agent) }
        let asking = FactoryAgent.allCases.count { $0.isAsking(in: store, agent: agent) }
        row(.all, "All", "すべて", meta: "\(FactoryAgent.allCases.count) 体")
        row(.running, "Run", "実行中", live: running > 0 ? "● \(running) 体" : nil, meta: running > 0 ? "" : "なし")
        row(.asking, "Ask", "承認待ち", meta: asking > 0 ? "\(asking) 件" : "なし")
        row(.history, "Log", "完了・履歴", meta: "過去のセッション")
    }

    private func row(_ filter: WorksModel.AgentFilter, _ number: String, _ name: String, live: String? = nil, meta: String) -> some View {
        IndexRow(number: number, name: name, live: live, meta: meta, isSelected: works.agentFilter == filter) { works.agentFilter = filter }
    }
}

/// What an agent wants to do and cannot take back: the action, why it asks, 承認する / 差し戻し.
struct AgentApproval: View {
    let agent: String
    let action: String
    let reason: String
    var since: Date?
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("APPROVAL — 承認待ち").factoryLabel(tracking: 3.3)
                Spacer()
                if let since {
                    Text("\(since.formatted(.relative(presentation: .numeric).locale(Locale(identifier: "ja_JP"))))に提示").factoryCaption()
                }
            }
            Text(action).factoryBody()
            Text("理由： \(reason)").font(.harness(size: 12.5)).lineSpacing(6).foregroundStyle(FactoryDesign.link)
                .fixedSize(horizontal: false, vertical: true)
            Text("依頼元： \(agent)").font(.harness(size: 12.5)).foregroundStyle(FactoryDesign.link)
            Text("承認すると、この操作を実行します。取り消せないことがあります。").factoryBody(dim: true)
            HStack(spacing: 18) {
                Button("承認する") { answer(true) }.buttonStyle(.factoryBox)
                Button("差し戻し") { answer(false) }
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .factoryLine(.bottom)
        .accessibilityElement(children: .contain)
    }
}

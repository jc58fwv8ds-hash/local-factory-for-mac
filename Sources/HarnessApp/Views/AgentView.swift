import HarnessCore
import SwiftUI
import UniformTypeIdentifiers

/// The Remote screen: the iPhone that works with this Mac, and what was made on its request. What the agent itself
/// does moved to the Agents screen (2026-12-23).
struct AgentView: View {
    @Bindable var agent: AgentStore
    @Bindable var link: AgentRemoteLink = .shared
    var onInstallRemoteApp: () -> Void = {}
    @State private var showingProjectList = false
    @State private var showingFolderPicker = false
    @State private var openCards: Set<String> = []

    var body: some View {
        FactoryScreen {
            FactoryHead(eyebrow: "Remote — iPhone", title: "Remote",
                        sub: Text(link.connectedCount > 0 ? "\(link.connectedCount) 台 接続済み" : "iPhone 未接続")
                            .foregroundStyle(link.connectedCount > 0 ? FactoryDesign.live : FactoryDesign.sub)
                            + Text(agent.activeProject.map { " ／ \($0.name)" } ?? "")) {
                HStack(spacing: 18) {
                    if !agent.projectList.isEmpty { Button("プロジェクトを選ぶ") { showingProjectList = true } }
                    Button("フォルダを選ぶ") { showingFolderPicker = true }
                }
            }
            AgentRemoteCard(link: link, onInstallApp: onInstallRemoteApp)
            FactoryEntry(label: "Production — 制作の記録", isLast: true) {
                if agent.productionCards.isEmpty {
                    Text("iPhone から頼んだ制作は、ここに並びます。まだありません。").factoryBody(dim: true)
                }
                ForEach(agent.productionCards) { card in
                    AgentRow(title: card.title, lines: [[card.kind.name, card.status.name,
                                                         card.createdAt.formatted(date: .numeric, time: .shortened)].joined(separator: " ／ ")]) {
                        Button(openCards.contains(card.id) ? "閉じる" : "詳細") {
                            if openCards.remove(card.id) == nil { openCards.insert(card.id) }
                        }
                    }
                    if openCards.contains(card.id) { ProductionCardDetailView(card: card) }
                }
            }
        }
        .sheet(isPresented: $showingProjectList) {
            ProjectListView(store: agent, onSelect: { id in
                agent.activeProject = agent.projectList.first { $0.id == id }
                showingProjectList = false
            })
        }
        .fileImporter(isPresented: $showingFolderPicker, allowedContentTypes: [.directory], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { agent.selectProject(id: url.path) }
        }
    }
}

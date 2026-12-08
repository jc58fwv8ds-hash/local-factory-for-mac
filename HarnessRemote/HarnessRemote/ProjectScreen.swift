import HarnessWire
import SwiftUI

/// The project conversation tab (2026-12-08): the same paired Mac link as the agent tab, carrying whichever project
/// is selected on the Mac instead of Computer Use. No project picker here (phase 1): the Mac's own selection decides.
@MainActor
struct ProjectScreen: View {
    /// Shared with AgentScreen: one pairing, one link, for every tab on this Mac.
    @Bindable var client: AgentClient
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            Group {
                if client.saved == nil { notPaired } else { conversation }
            }
            .navigationTitle(client.projectName ?? "会話")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { if client.saved != nil, !client.isConnected { client.connect() } }
        .onChange(of: scenePhase) { if scenePhase == .active { client.resume() } }
    }

    private var notPaired: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("「エージェント」タブで Mac とつないでください。つなぐと、ここに Mac で選んでいるプロジェクトの会話が出ます。")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    private var conversation: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: client.isConnected ? "lock.shield.fill" : "exclamationmark.triangle")
                Text(client.isConnected ? (client.projectName ?? "プロジェクトが選ばれていません") : client.status).font(.footnote)
                Spacer()
            }
            .foregroundStyle(client.isConnected ? (client.projectName == nil ? .orange : .green) : .orange)
            .padding(.horizontal).padding(.vertical, 6)
            if !client.projectNotice.isEmpty {
                Text(client.projectNotice).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
            }
            ScrollViewReader { proxy in
                List {
                    ForEach(client.projectMessages) { message in
                        bubble(message.content, isUser: message.role == .user).id(message.id)
                    }
                    if client.projectIsGenerating {
                        bubble(client.projectStreamingText?.isEmpty == false ? client.projectStreamingText! : "…", isUser: false)
                            .id("streaming")
                    }
                }
                .listStyle(.plain)
                .scrollDismissesKeyboard(.interactively)
                .onTapGesture { typing = false }
                .refreshable { client.refreshProjectHistory() }
                .onChange(of: client.projectMessages.count) { scrollToEnd(proxy) }
                .onChange(of: client.projectStreamingText) { scrollToEnd(proxy) }
            }
            HStack(alignment: .bottom) {
                TextField("このプロジェクトに送る指示", text: $client.projectDraft, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...4)
                    .focused($typing)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("閉じる") { typing = false }
                        }
                    }
                if client.projectIsGenerating {
                    Button("止める") { client.interruptProject() }.buttonStyle(.bordered)
                } else {
                    Button("送る") { client.sendProjectDraft(); typing = false }.buttonStyle(.borderedProminent)
                        .disabled(client.projectDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding()
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        if client.projectIsGenerating { proxy.scrollTo("streaming", anchor: .bottom) }
        else if let last = client.projectMessages.last { proxy.scrollTo(last.id, anchor: .bottom) }
    }

    private func bubble(_ text: String, isUser: Bool) -> some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            Text(text).padding(10)
                .background(
                    isUser ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12)
                )
            if !isUser { Spacer(minLength: 40) }
        }
        .listRowSeparator(.hidden)
    }
}

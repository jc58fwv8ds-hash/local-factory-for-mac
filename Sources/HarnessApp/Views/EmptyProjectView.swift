import SwiftUI

/// The main area when the current mode has no selected project: start a chat, or start / open a project.
struct EmptyProjectView: View {
    @Bindable var store: WorkspaceStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.workspaceMode == .chat {
                FactoryHead(eyebrow: "Chat", title: "チャットを始めましょう",
                            sub: "会話・画像・動画はここで。アプリを作るときは CODE に切り替えます。")
                FactoryTextLink(title: "新しいチャット") { store.startNewChat() }
                    .padding(.top, 18)
            } else {
                FactoryHead(eyebrow: "Projects", title: "プロジェクトを始めましょう",
                            sub: "新しく作るか、既存のソースフォルダを Local Factory へ追加できます。")
                HStack(spacing: 24) {
                    FactoryTextLink(title: "プロジェクトを見る") {
                        store.selectedSection = .projects
                    }
                    FactoryTextLink(title: "新規プロジェクト") {
                        store.isShowingNewProject = true
                    }
                }
                .padding(.top, 18)
            }
            Spacer()
        }
        .padding(.horizontal, 30).padding(.top, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

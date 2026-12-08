import SwiftUI

@main
struct HarnessRemoteApp: App {
    /// One pairing, one link, shared by the agent and project tabs (2026-12-08).
    @State private var client = AgentClient()

    var body: some Scene {
        WindowGroup {
            TabView {
                AgentScreen(client: client).tabItem { Label("エージェント", systemImage: "cursorarrow.motionlines") }
                ProjectScreen(client: client).tabItem { Label("会話", systemImage: "bubble.left.and.bubble.right") }
                ContentView().tabItem { Label("制作指示", systemImage: "hammer") }
            }
        }
    }
}

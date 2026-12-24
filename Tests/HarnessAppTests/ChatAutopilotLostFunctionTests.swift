import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// CHAT版AUTOPILOTの既知の弱点1件目(2026-12-24、監督指示):「削除文が表示されない」の裏取り。`LostFunctionCheck`と
/// `RunVerdict`は単体では確認済み(`LostFunctionCheckTests.swift`)、CHAT への中継も任意の文字列では確認済み
/// (`ChatAutopilotTests.swift`)。だが、実際にモデルが書いた変更が `LostFunctionCheck` に引っかかり、かつ CHAT から
/// 頼んだ場合に、その文がちゃんと「頼んだ側の CHAT」まで届くかを通しで確かめたテストはなかった。それをここで確かめる。
@MainActor
struct ChatAutopilotLostFunctionTests {
    private static let withDelete = """
    struct PlantRowView: View {
        let plant: Plant
        let onDelete: (Plant) -> Void
        var body: some View {
            Text(plant.name)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { onDelete(plant) } label: { Label("削除", systemImage: "trash") }
                }
        }
    }
    """
    private static let withoutDelete = "struct PlantRowView: View { let plant: Plant\n var body: some View { Text(plant.name) } }"
    private static func edit(_ old: String, _ new: String) -> String { "<<<<<<< いま\n\(old)\n=======\n\(new)\n>>>>>>> 変更後" }

    /// Builds a chat-asked, real multi-file autopilot run (the same `FileChangeSession`/`FileChangeAutopilot` wiring
    /// `ActivityInspectorPresentation.swift` uses in production) whose model answer removes the delete-by-swipe
    /// feature from `First.swift` without being asked to, and reports back exactly as the real app does: to the
    /// project and, because `chatAutopilot.asking` is set the way `startChatAutopilot` leaves it, to the chat too.
    private func run(removesDelete: Bool) async throws -> (store: WorkspaceStore, projectID: UUID, chatID: UUID) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("chat-lost-function-\(UUID())")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        try Data("IPHONEOS_DEPLOYMENT_TARGET = 18.0; /* First.swift */ /* Second.swift */".utf8)
            .write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        try Data(Self.withDelete.utf8).write(to: root.appendingPathComponent("First.swift"))
        try Data("let second = 1\n".utf8).write(to: root.appendingPathComponent("Second.swift"))

        let base = FileManager.default.temporaryDirectory.appendingPathComponent("chat-lost-function-store-\(UUID())")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let chatID = UUID(), projectID = UUID()
        var chat = ProjectRecord(project: HarnessProject(id: chatID, name: "チャット", summary: "チャット", targets: [.iPhone], stage: .design,
                                                          progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        chat.project.conversation = [ConversationMessage(role: .user, content: "植物の行をいい感じに直して。", origin: .user)]
        let project = ProjectRecord(project: HarnessProject(id: projectID, name: "植物アプリ", summary: "植物アプリ", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []),
                                    sourceLocation: root.path, kind: .code)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        try repository.saveLibrary(ProjectLibrary(records: [chat, project], selectedProjectID: chatID))
        let store = WorkspaceStore(repository: repository)
        store.chatAutopilot.asking[projectID] = .init(chatID: chatID)   // what startChatAutopilot leaves behind

        let model = ScriptedWriter(written: ["First.swift": [removesDelete ? Self.edit(Self.withDelete, Self.withoutDelete) : Self.edit(Self.withDelete, Self.withDelete + "\n// 見た目だけ")]], checked: ["OK"])
        let plan = ArtifactCreationPlan(instruction: "植物の行をいい感じに直して。", targets: [ArtifactCreationTarget(relativePath: "First.swift", instruction: "直す")])
        var generated: (() -> Void)?
        let session = FileChangeSession(
            rootPath: root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
            editor: ProjectFileEditor(), gitCheckpointProvider: NoCheckpoints(), inferenceProvider: model,
            validationProvider: Passing(after: 0, whileFirstIsThere: false, breaking: nil, output: nil),
            onGenerationEvent: { event in if case .started = event { return }; generated?() })
        await session.loadFiles()
        let autopilot = session.autopilot
        autopilot.secondWriterModel = { nil as ModelSelection? }
        var good: Bool?
        // The exact wiring ActivityInspectorPresentation.swift gives FileChangeReviewView in production.
        autopilot.onReport = { [weak store] in store?.autopilotReported($0, projectID: projectID) }
        autopilot.onEnded = { [weak store] g, closed in good = g; store?.autopilotEnded(good: g, closed: closed, projectID: projectID) }
        generated = { Task { autopilot.generationFinished(session) { Task {
            _ = await session.applyProposal()
            autopilot.applied(session)
            if !session.canContinueArtifactPlan { session.validation.start(onComplete: { _ in Task { await session.autopilot.validationFinished(session) } }) }
        } } } }
        FileChangeAutopilot.keepTestsRequested("植物の行をいい感じに直して。", root: root.path)
        await session.startArtifactPlan(plan)
        autopilot.start(session)

        for _ in 0..<600 where good == nil {
            try await Task.sleep(for: .milliseconds(10))
            if !session.validation.isRunning, autopilot.isOn { await session.autopilot.validationFinished(session) }
        }
        #expect(good != nil, "the run did not end")
        try? await Task.sleep(for: .milliseconds(50))   // autopilotEnded's own completion work
        return (store, projectID, chatID)
    }

    @Test func whenTheModelDeletesAFeatureUnasked_theChatThatAskedIsToldAboutIt() async throws {
        let (store, projectID, chatID) = try await run(removesDelete: true)
        let projectText = store.library.records.first { $0.id == projectID }?.project.conversation.map(\.content).joined(separator: "\n") ?? ""
        let chatText = store.library.records.first { $0.id == chatID }?.project.conversation.map(\.content).joined(separator: "\n") ?? ""
        #expect(projectText.contains("前にあった「削除」が、アプリのどこからもできなくなっています"), "project chat: \(projectText)")
        #expect(chatText.contains("前にあった「削除」が、アプリのどこからもできなくなっています"), "asking chat did not get the deletion sentence: \(chatText)")
    }

    /// Control: when nothing is lost, neither chat says anything was.
    @Test func whenNothingIsLost_neitherChatMentionsIt() async throws {
        let (store, projectID, chatID) = try await run(removesDelete: false)
        let projectText = store.library.records.first { $0.id == projectID }?.project.conversation.map(\.content).joined(separator: "\n") ?? ""
        let chatText = store.library.records.first { $0.id == chatID }?.project.conversation.map(\.content).joined(separator: "\n") ?? ""
        #expect(!projectText.contains("できなくなっています"))
        #expect(!chatText.contains("できなくなっています"))
    }
}

import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// CHAT版AUTOPILOTの既知の弱点2件目(2026-12-24、監督指示):「強制終了時に保存が失われる」の裏取り。`AutopilotRun`／
/// `tellStoppedRuns`は、進み具合を直接渡す形では確認済み(`StoppedRunTests.swift`)。だが、それが実際の
/// `FileChangeSession`/`FileChangeAutopilot`(本番と同じ配線)を使って、1つ目のファイルまで本当に保存した直後に
/// アプリが(このテストでは)強制終了したのと同じ状況を作り、開き直した側で正しく拾えるかを通しで確かめたテストは
/// なかった。それをここで確かめる。
@MainActor
struct ChatAutopilotKillRecoveryTests {
    /// Builds a chat-asked, real two-file plan, drives only the first file through the actual apply/progress-record
    /// wiring `ActivityInspectorPresentation.swift`/`FileChangeReviewView.swift` use in production, then simply stops
    /// — standing in for the app process ending right there, the same as a `kill -9` would. Returns the repository so
    /// a fresh `WorkspaceStore` can be opened on it, the way the app opens on its saved workspace.json after a restart.
    private func killedAfterFirstFile() async throws -> (repository: WorkspaceRepository, root: URL, projectID: UUID, chatID: UUID, plan: ArtifactCreationPlan) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("chat-kill-recovery-\(UUID())")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        try Data("IPHONEOS_DEPLOYMENT_TARGET = 18.0; /* First.swift */ /* Second.swift */".utf8)
            .write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        try Data("let first = 1\n".utf8).write(to: root.appendingPathComponent("First.swift"))
        try Data("let second = 1\n".utf8).write(to: root.appendingPathComponent("Second.swift"))

        let base = FileManager.default.temporaryDirectory.appendingPathComponent("chat-kill-recovery-store-\(UUID())")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let chatID = UUID(), projectID = UUID()
        var chat = ProjectRecord(project: HarnessProject(id: chatID, name: "チャット", summary: "チャット", targets: [.iPhone], stage: .design,
                                                          progress: 0, currentActivity: "", workItems: [], activity: []), kind: .chat)
        chat.project.conversation = [ConversationMessage(role: .user, content: "買い物リストにメモを書けるようにして", origin: .user)]
        let project = ProjectRecord(project: HarnessProject(id: projectID, name: "買い物リスト", summary: "買い物リスト", targets: [.iPhone], stage: .design,
                                                            progress: 0, currentActivity: "", workItems: [], activity: []),
                                    sourceLocation: root.path, kind: .code)
        let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
        try repository.saveLibrary(ProjectLibrary(records: [chat, project], selectedProjectID: chatID))
        let store = WorkspaceStore(repository: repository)
        store.chatAutopilot.asking[projectID] = .init(chatID: chatID)
        // What runAutopilot (WorkspaceStore+Autopilot.swift) does before a plan-driven run starts: without this,
        // AutopilotRequests never has a run to tell about, no matter what the session itself does.
        AutopilotRequests.shared.startsRun("買い物リストにメモを書けるようにして", chatID: chatID, projectID: projectID)
        // recordArtifactPlanProgress's own keepPlan only updates the run's planID while this matches: without it,
        // the plan progress is recorded on the project but never reaches AutopilotRequests at all (silently a no-op).
        store.beginFileEdit(try #require(store.library.records.first { $0.id == projectID }))

        let model = ScriptedWriter(written: ["First.swift": ["<<<<<<< いま\nlet first = 1\n=======\nlet first = 2\n>>>>>>> 変更後"]], checked: [])
        let plan = ArtifactCreationPlan(instruction: "買い物リストにメモを書けるようにして", targets: [
            ArtifactCreationTarget(relativePath: "First.swift", instruction: "書く"), ArtifactCreationTarget(relativePath: "Second.swift", instruction: "書く"),
        ])
        var generated: (() -> Void)?
        let session = FileChangeSession(
            rootPath: root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
            editor: ProjectFileEditor(), gitCheckpointProvider: NoCheckpoints(), inferenceProvider: model,
            validationProvider: Passing(after: 0, whileFirstIsThere: false, breaking: nil, output: nil),
            onGenerationEvent: { event in if case .started = event { return }; generated?() })
        await session.loadFiles()
        let autopilot = session.autopilot
        autopilot.secondWriterModel = { nil as ModelSelection? }
        autopilot.onReport = { [weak store] in store?.autopilotReported($0, projectID: projectID) }
        // Nothing calls autopilotEnded: the process is gone before this run ever ends.
        var appliedFirstFile = false
        generated = { Task { autopilot.generationFinished(session) { Task {
            _ = await session.applyProposal()
            if let plan = session.artifactPlan { store.recordArtifactPlanProgress(plan, projectID: projectID) }
            // The kill itself: cut off before `applied(session)` can schedule the next file's generation, the same
            // way the real app's process would vanish mid-flight rather than politely finish this step.
            autopilot.interrupted()
            session.stopAll()
            appliedFirstFile = true
        } } } }
        FileChangeAutopilot.keepTestsRequested("買い物リストにメモを書けるようにして", root: root.path)
        await session.startArtifactPlan(plan)
        store.recordArtifactPlanStarted(plan, projectID: projectID)   // what the view's .task does right after starting the plan
        autopilot.start(session)

        for _ in 0..<600 where !appliedFirstFile {
            try await Task.sleep(for: .milliseconds(10))
        }
        try? await Task.sleep(for: .milliseconds(50))
        return (repository, root, projectID, chatID, session.artifactPlan ?? plan)
    }

    @Test func aKillRightAfterTheFirstFileIsSavedAndToldOnRestart() async throws {
        let (repository, root, projectID, chatID, plan) = try await killedAfterFirstFile()
        defer { AutopilotRequests.shared.forgetUnfinished(projectID: projectID); AutopilotRequests.shared.forgetRun(projectID: projectID) }
        #expect(plan.completedPaths == ["First.swift"], "最初のファイルが完了として記録されていない: \(plan.completedPaths)")
        // What a restart would read is only this: what was actually flushed to disk before the kill.
        #expect((try? String(contentsOf: root.appendingPathComponent("First.swift"), encoding: .utf8))?.contains("let first = 2") == true,
                "1つ目のファイルの保存自体が失われている")

        let restarted = WorkspaceStore(repository: repository)
        restarted.tellStoppedRuns()
        let projectText = restarted.library.records.first { $0.id == projectID }?.project.conversation.map(\.content).joined(separator: "\n") ?? ""
        let chatText = restarted.library.records.first { $0.id == chatID }?.project.conversation.map(\.content).joined(separator: "\n") ?? ""
        #expect(projectText.contains("Factory が終わりました") && projectText.contains("2 つのファイルのうち 1 つまで書いて、保存してあります"), "project: \(projectText)")
        #expect(chatText.contains("Factory が終わりました") && chatText.contains("AUTOPILOT で「続けて」と書けば"), "chat: \(chatText)")

        // 「続けて」 must go on from the file already saved, not redo the whole request over it.
        let rest = AutopilotRequests.shared.rest(of: try #require(restarted.library.records.first { $0.id == projectID }))
        guard case .files(let left) = rest else { Issue.record("rest was not .files: \(String(describing: rest))"); return }
        #expect(left.completedPaths == ["First.swift"] && left.targets.map(\.relativePath) == ["First.swift", "Second.swift"])
    }
}

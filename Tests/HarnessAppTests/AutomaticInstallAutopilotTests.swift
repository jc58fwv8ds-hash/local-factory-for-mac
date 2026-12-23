import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// An app already on an iPhone goes back on it after a good AUTOPILOT run. Nobody asks for that install, so the limits of
/// automatic installs hold for it (2026-12-23; until then it had none). In the consumption suite: the request queue is one.
extension AutopilotConsumptionTests {
    /// An iPhone that is ready, and counts what is put on it.
    final class Phone: PhysicalDeviceProviding, @unchecked Sendable {
        struct Failure: LocalizedError { var errorDescription: String? }
        private let lock = NSLock()
        private var count = 0
        var runs: Int { lock.withLock { count } }
        var isConnected = true, isReady = true
        var failure: String?
        let device = PhysicalAppleDevice(id: "11111111-1111-1111-1111-111111111111", name: "iPhone", modelName: "iPhone", osVersion: "27.0",
                                         connection: .wired, isPaired: true, isDeveloperModeEnabled: true, isBooted: true, reachability: .available)

        func listDevices() async throws -> [PhysicalAppleDevice] { isConnected ? [device] : [] }
        func inspect(rootPath: String, device: PhysicalAppleDevice) async throws -> PhysicalDeviceReadiness {
            PhysicalDeviceReadiness(
                device: device,
                project: .init(containerName: "A.xcodeproj", scheme: "A", productName: "A", bundleIdentifier: "local.harness.a", signingStyle: .automatic,
                               developmentTeam: "ABCDE12345", isIOSApplication: true),
                requirements: isReady ? [] : [.unlockDevice],
                preparation: .init(deviceIdentifier: device.deviceIdentifier, pairing: .met, tunnel: .met, developerMode: .met, ddiServices: .met, passcode: .met))
        }
        func run(rootPath: String, device: PhysicalAppleDevice,
                 onStage: @escaping @Sendable (PhysicalDeviceRunStage) async -> Void) async throws -> PhysicalDeviceRunReport {
            lock.withLock { count += 1 }
            if let failure { throw Failure(errorDescription: "\(failure) /tmp/\(UUID().uuidString)/A.app") }
            return PhysicalDeviceRunReport(deviceName: device.name, productName: "A", bundleIdentifier: "local.harness.a",
                                           deviceIdentifier: device.deviceIdentifier)
        }
    }

    /// The project's app is on the iPhone already.
    private func putOnPhone(_ project: ProjectRecord, of store: WorkspaceStore, _ phone: Phone) throws {
        store.installRecords.record(DeviceInstallRecord(appKey: try #require(project.sourceLocation), appName: "A",
                                                        deviceIdentifier: phone.device.deviceIdentifier, deviceName: "iPhone", profile: nil))
    }

    /// The words sent from the chat with AUTOPILOT, and a run of them that ends well.
    private func runToTheEnd(_ text: String, in store: WorkspaceStore, project: UUID, _ fixture: Fixture) async throws {
        store.instruction = text
        #expect(store.chooseAutopilotDestination())
        let choice = try #require(store.chatAutopilot.choice)
        choice.choose(.project(project))
        #expect(store.startChatAutopilot(choice), "\(choice.problem ?? "")")
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        store.autopilotFileEditContext = nil
        store.autopilotEnded(good: true, closed: false, projectID: project)
        #expect(await fixture.waitFor { store.chatAutopilot.asking.isEmpty })
    }

    private func openNewChat(in store: WorkspaceStore) -> UUID {
        var chat = store.library.records.first { $0.effectiveKind == .chat }!
        chat = ProjectRecord(project: HarnessProject(id: UUID(), name: "別のチャット", summary: "チャット", targets: [.iPhone], stage: .design, progress: 0,
                                                     currentActivity: "", workItems: [], activity: []), sourceLocation: nil, kind: .chat)
        store.library.records.append(chat)
        store.library.select(chat.id)
        return chat.id
    }

    @Test func oneRequestIsPutBackThreeTimesWhicheverSessionAsks() async throws {
        let phone = Phone()
        let fixture = try Fixture(projects: [("買い物リスト", "")], phone: phone)
        defer { fixture.close() }
        let project = try fixture.project("買い物リスト"), root = try #require(project.sourceLocation)
        try putOnPhone(project, of: fixture.store, phone)

        try await runToTheEnd("買い物リストの文字を大きくして", in: fixture.store, project: project.id, fixture)
        #expect(phone.runs == 1 && fixture.messages(project.id).contains("直した版を iPhone に入れ直します。"))
        try await runToTheEnd("続けて", in: fixture.store, project: project.id, fixture)
        #expect(phone.runs == 2)
        _ = openNewChat(in: fixture.store)
        try await runToTheEnd("買い物リストの文字を、大きくして。", in: fixture.store, project: project.id, fixture)
        #expect(phone.runs == 3)

        // Factory started again, the folder connected as a new project, a new chat: the same work.
        let repository = WorkspaceRepository(fileURL: fixture.base.appendingPathComponent("again.json"))
        let again = ProjectRecord(project: HarnessProject(id: UUID(), name: "買い物", summary: "", targets: [.iPhone], stage: .design, progress: 0,
                                                          currentActivity: "", workItems: [], activity: []), sourceLocation: root, kind: .code)
        try repository.saveLibrary(ProjectLibrary(records: [fixture.store.library.records.first { $0.effectiveKind == .chat }!, again]))
        let restarted = WorkspaceStore(repository: repository, inferenceProvider: Fixture.Answer(), physicalDeviceProvider: phone,
                                       managedProjectDirectory: ManagedProjectDirectory(baseDirectory: fixture.base))
        defer { AutopilotRequests.shared.store.removeObject(forKey: AutopilotRequests.askedKey(again.id)) }
        restarted.installRecords = fixture.store.installRecords
        restarted.automaticInstalls = AutomaticInstallLimiter(folder: fixture.base.appendingPathComponent("installs"))
        restarted.workspaceMode = .chat
        let chat = openNewChat(in: restarted)
        func messages(_ id: UUID) -> [String] { restarted.library.records.first { $0.id == id }?.project.conversation.map(\.content) ?? [] }
        for text in ["買い物リストの文字を大きくして", "続けて"] {
            try await runToTheEnd(text, in: restarted, project: again.id, fixture)
            #expect(phone.runs == 3)
            #expect(messages(again.id).last?.contains("上限（3回）") == true && messages(again.id).last?.contains("「iPhone に入れて」と書いて") == true)
            #expect(messages(chat).last?.contains("上限（3回）") == true && messages(chat).last?.contains("CODE のプロジェクト画面で") == true)
        }
        #expect(!messages(again.id).contains("直した版を iPhone に入れ直します。"))

        // Asked for in words, it is done; and another request is another work.
        restarted.library.select(again.id)
        restarted.workspaceMode = .code
        restarted.instruction = "iPhone に入れて"
        #expect(restarted.submitDeviceRun())
        #expect(await fixture.waitFor { messages(again.id).last?.contains("入れて、開きました") == true })
        #expect(phone.runs == 4)
        restarted.workspaceMode = .chat
        restarted.library.select(chat)
        try await runToTheEnd("買い物リストに日付を付けて", in: restarted, project: again.id, fixture)
        #expect(phone.runs == 5)
    }

    @Test func theSameFailureThreeTimesEndsTheWorkAndIsSaidInBothChats() async throws {
        let phone = Phone()
        phone.failure = "署名できませんでした"
        let fixture = try Fixture(projects: [("買い物リスト", "")], phone: phone)
        defer { fixture.close() }
        let project = try fixture.project("買い物リスト")
        try putOnPhone(project, of: fixture.store, phone)
        for round in 1...4 {
            try await runToTheEnd(round == 1 ? "買い物リストの文字を大きくして" : "続けて", in: fixture.store, project: project.id, fixture)
            #expect(phone.runs == min(round, 3))
            for id in [project.id, fixture.chatID] {
                #expect(fixture.messages(id).last?.contains("同じ失敗が3回続いたため") == (round >= 3), "\(round)")
            }
        }
    }

    /// Nothing is put on an iPhone that is not there or not ready, so nothing is counted.
    @Test func aPhoneThatIsNotThereUsesUpNoTry() async throws {
        let phone = Phone()
        let fixture = try Fixture(projects: [("買い物リスト", "")], phone: phone)
        defer { fixture.close() }
        let project = try fixture.project("買い物リスト"), root = try #require(project.sourceLocation)
        try putOnPhone(project, of: fixture.store, phone)
        phone.isConnected = false
        try await runToTheEnd("買い物リストの文字を大きくして", in: fixture.store, project: project.id, fixture)
        phone.isConnected = true
        phone.isReady = false
        try await runToTheEnd("続けて", in: fixture.store, project: project.id, fixture)
        #expect(phone.runs == 0)
        let work = AutomaticInstallWork(appPath: root, request: "買い物リストの文字を大きくして")
        for _ in 0..<3 { #expect(fixture.store.automaticInstalls.begin(work) == nil) }
        #expect(fixture.store.automaticInstalls.begin(work) == .tries)
    }

    /// The words a work is counted by: the person's own, kept for the next start, and the same through 「続けて」 and 「その案で」.
    @Test func theWordsAskedForAreKept() throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, project = try fixture.project("買い物リスト")
        store.library.select(project.id)
        store.workspaceMode = .code
        func ask(_ text: String) {
            store.instruction = text
            _ = store.submitCodeAutopilot()
            store.autopilotFileEditContext = nil
        }
        func kept() -> String { AutopilotRequests().asked(projectID: project.id) }   // a new start: only what is on the disk
        ask("買い物リストの文字を大きくして")
        #expect(kept() == "買い物リストの文字を大きくして")
        ask("続けて")
        #expect(kept() == "買い物リストの文字を大きくして")
        ask("この画面はどう使うの？")   // a question is answered, not built
        #expect(kept() == "買い物リストの文字を大きくして")
        ask("一覧に日付を付けて")
        store.library.updateProject(project.id) { $0.conversation.append(ConversationMessage(role: .assistant, content: "右端に付ける案です。", origin: .localModel)) }
        ask("その案で作って")
        #expect(kept() == "一覧に日付を付けて")
        AutopilotRequests.shared.asks("続けて", projectID: project.id)
        #expect(kept() == "一覧に日付を付けて")
    }
}

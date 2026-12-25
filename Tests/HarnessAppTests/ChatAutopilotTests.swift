import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// AUTOPILOT from a chat (2026-12-23). In the suite of the consumption tests, because the request queue is one for the whole
/// process and these must not run beside them.
extension AutopilotConsumptionTests {
    @MainActor
    final class Fixture {
        struct Picker: DirectorySelectionProviding {
            let url: URL?
            func chooseDirectory(message: String, prompt: String) -> URL? { url }
        }

        struct Answer: ModelInferenceProvider {
            var text: String?
            func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
                AsyncThrowingStream { $0.yield(text ?? "こう作る案があります。" + UUID().uuidString); $0.finish() }
            }
        }

        let base = FileManager.default.temporaryDirectory.appendingPathComponent("chat-autopilot-\(UUID().uuidString)", isDirectory: true)
        private(set) var store: WorkspaceStore
        private let make: () -> WorkspaceStore
        let chatID: UUID
        var managed: URL { base.appendingPathComponent("Harness/Projects", isDirectory: true) }
        var picked: URL { base.appendingPathComponent("elsewhere", isDirectory: true) }

        /// A chat on the screen, and the projects named, each with a folder of its own.
        init(projects: [(name: String, summary: String)] = [], talk: [(ConversationRole, String)] = [],
             phone: any PhysicalDeviceProviding = LocalPhysicalDeviceService(), answer: String? = nil,
             model: (any ModelInferenceProvider)? = nil) throws {
            AutopilotRequests.shared.pending = nil
            try FileManager.default.createDirectory(at: base.appendingPathComponent("elsewhere"), withIntermediateDirectories: true)
            var chat = Self.record("チャット", summary: "チャット", source: nil)
            chat.kind = .chat
            if answer != nil || model != nil { chat.project.selectedModel = ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner) }
            chat.project.conversation = talk.map { ConversationMessage(role: $0, content: $1, origin: $0 == .user ? .user : .localModel) }
            chatID = chat.id
            var records = [chat]
            for (index, project) in projects.enumerated() {
                let folder = base.appendingPathComponent("Existing\(index)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                records.append(Self.record(project.name, summary: project.summary, source: folder.path))
            }
            let repository = WorkspaceRepository(fileURL: base.appendingPathComponent("workspace.json"))
            try repository.saveLibrary(ProjectLibrary(records: records, selectedProjectID: chat.id))
            make = { [base] in
                let store = WorkspaceStore(repository: repository, inferenceProvider: model ?? Answer(text: answer), physicalDeviceProvider: phone,
                                           directorySelector: Picker(url: base.appendingPathComponent("elsewhere")), managedProjectDirectory: ManagedProjectDirectory(baseDirectory: base))
                store.workspaceMode = .chat
                store.installRecords = DeviceInstallRecordStore(file: base.appendingPathComponent("installs/device-installs.json"))
                store.automaticInstalls = AutomaticInstallLimiter(folder: base.appendingPathComponent("installs"))
                return store
            }
            store = make()
        }

        /// The app is gone in the middle of what it did, and opened again: what is on the disk is all there is.
        func restart() { store = make() }

        private static func record(_ name: String, summary: String, source: String?) -> ProjectRecord {
            ProjectRecord(project: HarnessProject(id: UUID(), name: name, summary: summary, targets: [.iPhone], stage: .design, progress: 0,
                                                  currentActivity: "", workItems: [], activity: []), sourceLocation: source, kind: source == nil ? .chat : .code)
        }

        func close() {
            for record in store.library.records {
                AutopilotRequests.shared.forgetUnfinished(projectID: record.id)
                AutopilotRequests.shared.store.removeObject(forKey: AutopilotRequests.askedKey(record.id))
            }
            AutopilotRequests.shared.pending = nil
            try? FileManager.default.removeItem(at: base)
        }

        func project(_ name: String) throws -> ProjectRecord { try #require(store.library.records.first { $0.project.name == name }) }
        func messages(_ id: UUID) -> [String] { store.library.records.first { $0.id == id }?.project.conversation.map(\.content) ?? [] }

        /// AUTOPILOT chosen and the words sent: the sheet.
        func ask(_ text: String) throws -> AutopilotDestinationChoice {
            store.instruction = text
            #expect(store.chooseAutopilotDestination())
            return try #require(store.chatAutopilot.choice)
        }

        /// Everything on the disk below the fixture, but for the library itself.
        var files: Set<String> {
            Set((FileManager.default.enumerator(atPath: base.path)?.allObjects as? [String] ?? []).filter { !$0.contains("workspace") })
        }

        func waitFor(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<1_000 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
            return condition()
        }
    }

    // MARK: - The boundary: nothing is written from a chat without the sheet's button

    @Test func choosingWritesNothingAndClosingKeepsTheWords() throws {
        let fixture = try Fixture(projects: [("料理メモ", "")])
        defer { fixture.close() }
        let store = fixture.store, files = fixture.files, library = store.library
        let choice = try fixture.ask("買い物リストのアプリを作って")
        // 2026-12-26 (A6, 監督判断): 新規も、経路完全一致(linked)のない既存候補も、既定では選ばれない。
        #expect(choice.destination == nil && choice.destinationPath == nil && !choice.canStart)
        choice.choose(.new)
        #expect(choice.destination == .new && choice.canStart)
        #expect(store.library == library && fixture.files == files)
        #expect(AutopilotRequests.shared.pending == nil && store.autopilotFileEditContext == nil)

        store.closeAutopilotChoice()
        #expect(store.chatAutopilot.choice == nil && store.instruction == "買い物リストのアプリを作って")
        #expect(!store.startChatAutopilot(choice))   // a closed sheet starts nothing
        #expect(store.library == library && fixture.files == files)
    }

    /// The plain 「送る」, a voice turn and a word from the iPhone: talk, whatever it asks for.
    @Test func aChatMessageNeverStartsOnItsOwn() async throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, files = fixture.files, project = try fixture.project("買い物リスト")
        for text in ["買い物リストのアプリを作って", "続けて"] {
            store.instruction = text
            store.submitInstruction()
            #expect(await fixture.waitFor { !store.isGenerating && fixture.messages(fixture.chatID).last?.hasPrefix("こう作る案があります。") == true })
            #expect(fixture.messages(fixture.chatID).contains(text))
        }
        #expect(store.acceptInstruction("買い物リストのアプリを直して", origin: .user, images: [], deliveryMode: .voice).status == .accepted)
        #expect(await fixture.waitFor { !store.isGenerating })
        #expect(store.acceptInstruction("買い物リストに日付を付けて", origin: .user, images: []).status == .accepted)
        #expect(await fixture.waitFor { !store.isGenerating })
        #expect(store.chatAutopilot.choice == nil && store.autopilotFileEditContext == nil && AutopilotRequests.shared.pending == nil)
        #expect(store.library.records.count == 2 && fixture.messages(project.id).isEmpty && fixture.files == files)
    }

    @Test func aSheetWithNothingChosenDoesNotStart() throws {
        let fixture = try Fixture(projects: [("料理メモ", ""), ("天気", "")])
        defer { fixture.close() }
        // A change to something, but to which project is not said: no place is chosen for the user.
        let choice = try fixture.ask("文字を大きくして")
        #expect(choice.destination == nil && choice.destinationPath == nil && !choice.canStart)
        #expect(!fixture.store.startChatAutopilot(choice) && fixture.store.chatAutopilot.choice === choice)
    }

    // MARK: - An existing project

    @Test func anExistingProjectIsWrittenToAndBothSidesAreTold() async throws {
        let fixture = try Fixture(projects: [("天気", ""), ("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, project = try fixture.project("買い物リスト")
        let choice = try fixture.ask("買い物リストの文字を大きくして")
        #expect(choice.candidates.first?.id == project.id && choice.candidates.first?.isSimilar == true)   // the likely one first, but not chosen for you
        // 2026-12-25: a name match alone no longer pre-selects (only this chat's own stored, exact destination may). The person chooses.
        #expect(choice.destination == nil && choice.destinationPath == nil && !choice.canStart)
        choice.choose(.project(project.id))
        #expect(choice.destination == .project(project.id) && choice.destinationPath == project.sourceLocation)
        #expect(store.startChatAutopilot(choice))
        #expect(!store.startChatAutopilot(choice))   // a second click

        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        let context = try #require(store.autopilotFileEditContext)
        #expect(context.projectID == project.id && context.initialInstruction.contains("買い物リストの文字を大きくして"))
        #expect(store.library.selectedProjectID == fixture.chatID && store.instruction.isEmpty)
        #expect(store.library.records.count == 3)
        #expect(fixture.messages(fixture.chatID).first == "買い物リストの文字を大きくして" && fixture.messages(project.id).first == "買い物リストの文字を大きくして")
        #expect(fixture.messages(fixture.chatID).filter { $0.contains("書き込み先は") }.count == 1)

        store.autopilotReported("できました。「iPhone に入れて」と書けば入ります。", projectID: project.id)
        #expect(fixture.messages(project.id).last == "できました。「iPhone に入れて」と書けば入ります。")
        #expect(fixture.messages(fixture.chatID).last?.contains("できました。CODE のプロジェクト画面で") == true)

        // The run over, what is written to the project afterwards is no longer the chat's.
        store.autopilotEnded(good: true, closed: true, projectID: project.id)
        store.note("あとの話", to: project.id)
        #expect(fixture.messages(project.id).last == "あとの話" && !fixture.messages(fixture.chatID).contains("あとの話"))
        #expect(!store.autopilotIsBusy || store.autopilotFileEditContext != nil)
    }

    /// The notes go to the project that was run and the chat that asked, whichever is on the screen by then.
    @Test func reportsReachBothAfterTheScreenHasMovedOn() async throws {
        let fixture = try Fixture(projects: [("天気", ""), ("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, project = try fixture.project("買い物リスト"), other = try fixture.project("天気")
        let first = try fixture.ask("買い物リストに日付を付けて")
        first.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        #expect(store.startChatAutopilot(first))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        store.library.select(other.id)
        store.autopilotReported("計画ができました。", projectID: project.id)
        store.autopilotEnded(good: false, closed: false, projectID: project.id)
        #expect(fixture.messages(project.id).contains("計画ができました。") && fixture.messages(fixture.chatID).contains("計画ができました。"))
        #expect(fixture.messages(other.id).isEmpty)
        #expect(await fixture.waitFor { store.chatAutopilot.asking.isEmpty })
    }

    @Test func aFolderThatIsGoneIsSaidOnTheSheet() throws {
        let fixture = try Fixture(projects: [("買い物リスト", ""), ("天気", "")])
        defer { fixture.close() }
        let project = try fixture.project("買い物リスト")
        let choice = try fixture.ask("買い物リストの文字を大きくして")
        choice.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        try FileManager.default.removeItem(atPath: try #require(project.sourceLocation))
        #expect(!fixture.store.startChatAutopilot(choice))
        #expect(choice.problem?.contains("見つかりません") == true && fixture.store.chatAutopilot.choice === choice)
        #expect(fixture.messages(fixture.chatID).isEmpty && fixture.store.chatAutopilot.asking.isEmpty)

        // Opened again it cannot be chosen at all.
        fixture.store.closeAutopilotChoice()
        let again = try fixture.ask("買い物リストの文字を大きくして")
        #expect(again.candidates.first { $0.id == project.id }?.isAvailable == false)
        again.choose(.project(project.id))
        #expect(!again.canStart)
    }

    // MARK: - A new project

    @Test func aNewProjectIsMadeWhereTheSheetSaid() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let store = fixture.store
        let choice = try fixture.ask("買い物リストのアプリを作って")
        #expect(choice.name == "買い物リスト" && choice.folderName == "KaimonoRisuto")
        // 2026-12-26 (A6, 監督判断): 新規は既定では選ばれない。開始不可で、経路の表示もまだない。
        #expect(choice.destination == nil && choice.destinationPath == nil && !choice.canStart)
        choice.choose(.new)
        let path = try #require(choice.destinationPath)
        #expect(path == fixture.managed.appendingPathComponent("KaimonoRisuto").standardizedFileURL.path)
        #expect(store.startChatAutopilot(choice))

        let made = try fixture.project("買い物リスト")
        #expect(made.sourceLocation.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
        #expect(made.effectiveKind == .code && FileManager.default.fileExists(atPath: path + "/KaimonoRisuto.xcodeproj"))
        #expect(store.library.selectedProjectID == fixture.chatID)
        #expect(store.library.records.first { $0.id == fixture.chatID }?.autopilotProjectID == made.id)
        #expect(fixture.messages(fixture.chatID).last?.contains("新しいプロジェクト「買い物リスト」") == true)
        #expect(await fixture.waitFor { store.autopilotFileEditContext?.projectID == made.id })

        // This chat's own exact destination (chat.autopilotProjectID == made.id) still pre-selects (2026-12-25/26:
        // only linked may, not a name match or 「作って」's wording); choosing 新規 anyway still finds the twin
        // and refuses until confirmed separate.
        store.autopilotEnded(good: true, closed: true, projectID: made.id)
        store.autopilotFileEditContext = nil
        let again = try fixture.ask("買い物リストのアプリを作って")
        #expect(again.destination == .project(made.id))
        again.choose(.new)
        #expect(again.twin?.id == made.id && !again.canStart && again.name == "買い物リスト 2" && again.folderName == "KaimonoRisuto2")
        #expect(!store.startChatAutopilot(again) && store.library.records.count == 2)
        again.confirmsSeparate = true
        #expect(again.canStart)
    }

    @Test func nameFolderAndPlaceCanBeChanged() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let store = fixture.store
        let choice = try fixture.ask("買い物リストのアプリを作って")
        choice.choose(.new)   // no linked project: not pre-selected (2026-12-26, A6)
        choice.rename("Family Shopping")
        #expect(choice.folderName == "FamilyShopping")   // follows the name until it is written by hand
        choice.renameFolder("Kaimono")
        choice.rename("家族の買い物")
        #expect(choice.folderName == "Kaimono")
        store.chooseAutopilotParent(for: choice)
        #expect(choice.folderPath == fixture.picked.appendingPathComponent("Kaimono").path)
        #expect(store.startChatAutopilot(choice))
        #expect(try fixture.project("家族の買い物").sourceLocation?.hasSuffix("/elsewhere/Kaimono") == true)
        #expect(!FileManager.default.fileExists(atPath: fixture.managed.path))
    }

    @Test func whatCannotBeMadeIsSaidBeforeItIsTried() throws {
        let fixture = try Fixture(projects: [("天気", "")])
        defer { fixture.close() }
        try FileManager.default.createDirectory(at: fixture.managed.appendingPathComponent("Taken"), withIntermediateDirectories: true)
        let choice = try fixture.ask("買い物リストのアプリを作って")
        choice.renameFolder("Taken")
        #expect(choice.newProblem?.contains("もうあります") == true && !choice.canStart)
        choice.renameFolder("existing0")   // another project's folder, elsewhere: the same app to an iPhone
        #expect(choice.newProblem?.contains("別のプロジェクト") == true && !choice.canStart)
        for bad in ["", "ab", "9lives", "買い物", "a/b", "..", String(repeating: "a", count: 41)] {
            choice.renameFolder(bad)
            #expect(choice.newProblem != nil, "\(bad)")
        }
        choice.renameFolder("Kaimono")
        choice.rename("  ")
        #expect(choice.newProblem != nil && !fixture.store.startChatAutopilot(choice))
        choice.rename("天気")
        #expect(choice.newProblem == nil && choice.twin?.name == "天気" && !choice.canStart)
        #expect(fixture.store.library.records.count == 2)
    }

    @Test func aProjectThatCouldNotBeMadeLeavesNothingBehind() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let choice = try fixture.ask("買い物リストのアプリを作って")
        choice.choose(.new)   // no linked project: not pre-selected (2026-12-26, A6)
        try Data().write(to: fixture.base.appendingPathComponent("Harness"))   // a file where the folder would go
        #expect(!fixture.store.startChatAutopilot(choice))
        #expect(choice.problem != nil && fixture.store.chatAutopilot.choice === choice)
        #expect(fixture.store.library.records.count == 1 && fixture.messages(fixture.chatID).isEmpty)
        #expect(!fixture.store.autopilotIsBusy && fixture.store.instruction == "買い物リストのアプリを作って")
    }

    // MARK: - What the words point at

    @Test func aShortGoAheadTakesWhatWasTalkedAbout() async throws {
        let fixture = try Fixture(talk: [(.user, "買い物リストのアプリを作りたい。家族で使う"), (.assistant, "案: 共有できるリストと、買ったら消えるチェック。")])
        defer { fixture.close() }
        let choice = try fixture.ask("じゃあ作って")
        // No project for this chat yet (no linked): nothing is pre-selected (2026-12-26, A6).
        #expect(choice.pointsBack && choice.name == "買い物リスト" && choice.destination == nil)
        choice.choose(.new)
        #expect(choice.text.contains("家族で使う") && choice.text.contains("買ったら消えるチェック"))
        #expect(fixture.store.startChatAutopilot(choice))
        let made = try fixture.project("買い物リスト")
        #expect(fixture.messages(fixture.chatID).contains("じゃあ作って"))
        #expect(fixture.messages(made.id).first == choice.text)   // the project has all it is built from
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext?.initialInstruction.contains("買ったら消えるチェック") == true })
    }

    @Test func aGoAheadWithNothingBeforeItAsksForWords() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        fixture.store.instruction = "お願い"
        #expect(!fixture.store.chooseAutopilotDestination() && fixture.store.chatAutopilot.choice == nil)
        #expect(fixture.store.notice?.message.contains("何を作るか") == true && fixture.store.instruction == "お願い")
    }

    @Test func continuingGoesOnWhereThisChatWroteLast() async throws {
        let fixture = try Fixture(projects: [("天気", ""), ("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, project = try fixture.project("買い物リスト")
        let first = try fixture.ask("買い物リストに日付を付けて")
        first.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        #expect(store.startChatAutopilot(first))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        store.autopilotEnded(good: false, closed: true, projectID: project.id)
        store.autopilotFileEditContext = nil

        let choice = try fixture.ask("お願い")
        #expect(choice.continues && choice.destination == .project(project.id) && choice.canStart)
        choice.choose(.project(try fixture.project("天気").id))   // nothing was ever asked of this one
        #expect(!store.startChatAutopilot(choice) && choice.problem?.contains("残っていません") == true)
        choice.choose(.project(project.id))
        #expect(store.startChatAutopilot(choice))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(store.autopilotFileEditContext?.initialInstruction.contains("買い物リストに日付を付けて") == true)
        store.autopilotEnded(good: false, closed: true, projectID: project.id)
        store.autopilotFileEditContext = nil

        // Something else was talked about since: 「お願い」 is that, 「続けて」 still the run.
        store.say("合計金額も出したいんだけど", as: .user, in: fixture.chatID)
        store.say("一覧の下に合計を出す案です。", in: fixture.chatID)
        let talked = try fixture.ask("お願い")
        #expect(!talked.continues && talked.text.contains("合計金額も出したい") && talked.destination == .project(project.id))
        store.closeAutopilotChoice()
        #expect(try fixture.ask("続けて").continues)
    }

    // MARK: - One at a time

    @Test func aSecondRunWaitsForTheFirst() async throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, project = try fixture.project("買い物リスト")
        let choice = try fixture.ask("買い物リストに日付を付けて")
        choice.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        // Asked for elsewhere while the sheet is open: it waits, and the sheet says why it cannot start.
        AutopilotRequests.shared.request("一覧を直して", projectID: project.id)
        #expect(store.autopilotFileEditContext == nil && AutopilotRequests.shared.pending != nil)
        #expect(!store.startChatAutopilot(choice) && choice.problem == ChatAutopilotWords.busy)
        store.closeAutopilotChoice()
        #expect(await fixture.waitFor { store.autopilotFileEditContext?.initialInstruction.contains("一覧を直して") == true })
        // And while a run is open, a chat is told so instead of being shown the sheet.
        #expect(!store.chooseAutopilotDestination() && store.notice?.message == ChatAutopilotWords.busy)
        #expect(store.instruction == "買い物リストに日付を付けて")
    }

    @Test func puttingItOnAniPhoneIsNotAskedForHere() throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        fixture.store.instruction = "iPhone に入れて"
        #expect(!fixture.store.chooseAutopilotDestination() && fixture.store.chatAutopilot.choice == nil)
        #expect(fixture.store.notice?.message.contains("CODE") == true)
    }
}

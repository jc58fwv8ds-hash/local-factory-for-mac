import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 「いい感じに直して」 from where it is written to the run that begins, or does not (2026-12-24).
extension AutopilotConsumptionTests {
    /// Answers with what was read, or stops; what it was asked is kept.
    private actor Reader: ModelInferenceProvider {
        private var answers: [Result<String, Error>]
        private(set) var asked: [InferenceRequest] = []
        init(_ answers: [Result<String, Error>]) { self.answers = answers }
        func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
            asked.append(request)
            let answer = answers.isEmpty ? .success("") : answers.removeFirst()
            return AsyncThrowingStream { stream in
                if case .success(let text) = answer { stream.yield(text); stream.finish() } else if case .failure(let error) = answer { stream.finish(throwing: error) }
            }
        }
    }

    private static let small = "import SwiftUI\n\nstruct Row: View {\n    var body: some View {\n        Text(name)\n            .font(.caption)\n    }\n}\n"
    private static let large = "import SwiftUI\n\nstruct Row: View {\n    var body: some View {\n        Text(name)\n            .font(.callout)\n    }\n}\n"
    private static let questions = #""questions":[{"question":"一覧の並び順はどうしますか？","options":["名前順","いまのまま"]}]"#
    private static let asks = #"{"fixes":[],"# + questions + "}"
    private static let fixes = #"{"fixes":[{"path":"App/Row.swift","before":"    .font(.caption)","after":"    .font(.callout)"}],"# + questions + "}"
    private static let lost = InferenceError.connectionFailed(.backburner, "応答を解析できません")

    /// A project with an iPhone app in its folder and the model that reads it.
    @MainActor
    private func app(_ answers: Result<String, Error>..., iPhone: Bool = true, talk: [(ConversationRole, String)] = []) throws -> (Fixture, Reader, ProjectRecord, URL) {
        let reader = Reader(answers), fixture = try Fixture(projects: [("水やり", "")], talk: talk, model: reader)
        let project = try fixture.project("水やり"), root = URL(fileURLWithPath: try #require(project.sourceLocation))
        for name in ["App", "App.xcodeproj"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true) }
        try Data((iPhone ? "IPHONEOS_DEPLOYMENT_TARGET = 18.0;" : "MACOSX_DEPLOYMENT_TARGET = 15.0;").utf8)
            .write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        try Data(Self.small.utf8).write(to: root.appendingPathComponent("App/Row.swift"))
        return (fixture, reader, project, root)
    }

    /// The sheet with the project chosen, and its button.
    @MainActor
    private func send(_ text: String, to project: ProjectRecord, _ fixture: Fixture) throws {
        let choice = try fixture.ask(text)
        choice.choose(.project(project.id))
        #expect(fixture.store.startChatAutopilot(choice))
    }

    @Test func whatCanBeDecidedRunsAndTheRestIsAsked() async throws {
        let (fixture, reader, project, _) = try app(.success(Self.fixes))
        defer { fixture.close() }
        let store = fixture.store
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        let context = try #require(store.autopilotFileEditContext)
        #expect(VagueRequest.rewrites(in: context.initialInstruction).map(\.path) == ["App/Row.swift"] && store.chatAutopilot.preparing.isEmpty)
        #expect(await reader.asked.count == 1)
        let request = try #require(await reader.asked.first)
        #expect(request.temperature == 0 && request.structuredOutput == .vagueRequest && request.messages.first?.content.contains(Self.small) == true)
        // In the chat that asked and in the project: that it is read, then what is done and what is asked.
        for id in [fixture.chatID, project.id] {
            let messages = fixture.messages(id)
            #expect(messages.filter { $0.hasPrefix("どこをどう直すかは書かれていないので") }.count == 1)
            #expect(messages.last?.contains("\n・小さい文字を大きくする(Row.swift)") == true && messages.last?.contains("1. 一覧の並び順はどうしますか？\n　A: 名前順\n　B: いまのまま") == true)
        }
        #expect(AutopilotRequests.shared.run(projectID: project.id)?.chatID == fixture.chatID)
        store.autopilotEnded(good: true, closed: false, projectID: project.id)
        store.autopilotFileEditContext = nil
    }

    @Test func withNothingToDecideNothingRuns() async throws {
        let (fixture, _, project, root) = try app(.success(Self.asks))
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.contains("まだ何も変えていません") == true })
        let store = fixture.store
        #expect(store.autopilotFileEditContext == nil && AutopilotRequests.shared.pending == nil && !store.autopilotIsBusy)
        #expect(store.chatAutopilot.asking[project.id] == nil && AutopilotRequests.shared.run(projectID: project.id) == nil)
        #expect(try String(contentsOf: root.appendingPathComponent("App/Row.swift"), encoding: .utf8) == Self.small)
        // Opened again, there is no run to tell about.
        fixture.restart()
        #expect(!fixture.messages(project.id).contains { $0.contains("Factory が終わりました") })
    }

    @Test func aProjectWithoutAnIPhoneAppIsAskedAtOnce() async throws {
        let (fixture, reader, project, _) = try app(iPhone: false)
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.contains("どの画面の、何を、どう変えたいかを1つ、AUTOPILOT で書いてください(例") == true })
        #expect(await reader.asked.isEmpty)
        #expect(!fixture.store.autopilotIsBusy && fixture.store.autopilotFileEditContext == nil)
    }

    /// The model gone: started again twice, then said with the way on, and 「続けて」 reads it from there.
    @Test func aModelThatStopsIsSaidAndGoneOnWith() async throws {
        let (fixture, reader, project, _) = try app(.failure(Self.lost), .success(Self.asks))
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.contains("まだ何も変えていません") == true })
        #expect(await reader.asked.count == 2)

        let (gone, second, other, _) = try app(.failure(Self.lost), .failure(Self.lost), .failure(Self.lost), .success(Self.fixes))
        defer { gone.close() }
        try send("いい感じに直して。", to: other, gone)
        #expect(await gone.waitFor { gone.messages(gone.chatID).last?.contains("起動し直しても途中で止まります。") == true })
        #expect(gone.messages(gone.chatID).last?.contains("ファイルは、まだ変えていません。AUTOPILOT で「続けて」と書けば") == true)
        #expect(await second.asked.count == 3)
        #expect(!gone.store.autopilotIsBusy && gone.store.autopilotFileEditContext == nil && gone.store.chatAutopilot.asking[other.id] == nil)
        // Told already: not once more when it is opened again.
        let told = gone.messages(other.id).count
        gone.restart()
        #expect(gone.messages(other.id).count == told)
        gone.store.instruction = "続けて"
        #expect(gone.store.carriesOnFromReport)
        try send("続けて", to: other, gone)
        #expect(await gone.waitFor { gone.store.autopilotFileEditContext != nil })
        #expect(VagueRequest.rewrites(in: gone.store.autopilotFileEditContext?.initialInstruction).count == 1)
        gone.store.autopilotEnded(good: true, closed: false, projectID: other.id)
        gone.store.autopilotFileEditContext = nil
    }

    @Test func anotherFailureIsSaidWithItsReason() async throws {
        struct Full: LocalizedError { var errorDescription: String? { "長すぎます" } }
        let (fixture, reader, project, _) = try app(.failure(Full()))
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.hasPrefix("コードを読む途中で失敗しました(長すぎます)。ファイルは、まだ変えていません。") == true })
        #expect(await reader.asked.count == 1)
        fixture.store.instruction = "続けて"
        #expect(fixture.store.carriesOnFromReport && !fixture.store.autopilotIsBusy)
    }

    /// Stopped by the end of Factory: its lines are still in the request, so nothing is read again while they fit.
    @Test func continuingUsesTheLinesThatWereRead() async throws {
        let (fixture, reader, project, root) = try app(.success(Self.fixes), .success(Self.asks))
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        fixture.restart()
        AutopilotRequests.shared.pending = nil
        try send("続けて", to: project, fixture)
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        #expect(VagueRequest.rewrites(in: fixture.store.autopilotFileEditContext?.initialInstruction).count == 1)
        #expect(await reader.asked.count == 1)

        // Somebody changed the line meanwhile: read again, from the words alone.
        fixture.restart()
        try Data("import SwiftUI\n\nstruct Row: View {\n    var body: some View {\n        Text(name)\n    }\n}\n".utf8)
            .write(to: root.appendingPathComponent("App/Row.swift"))
        try send("続けて", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.contains("まだ何も変えていません") == true })
        #expect(fixture.store.autopilotFileEditContext == nil)
        let again = try #require(await reader.asked.last?.messages.first?.content)
        #expect(await reader.asked.count == 2)
        #expect(again.contains("依頼:\nいい感じに直して。\n") && !again.contains(".font(.callout)\n>>>"))
        #expect(AutopilotRequests.shared.lastText[project.id] == "いい感じに直して。")
    }

    /// The same in a project's own chat, sent there or with AUTOPILOT chosen.
    @Test(arguments: [true, false]) func inAProjectAsWell(_ chosen: Bool) async throws {
        let (fixture, reader, project, _) = try app(.success(Self.fixes), .success(Self.asks))
        defer { fixture.close() }
        let store = fixture.store
        store.library.select(project.id)
        store.workspaceMode = .code
        store.library.updateSelectedProject { $0.selectedModel = ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner) }
        func ask(_ text: String) throws {
            store.instruction = text
            if chosen { store.requestAutopilot(in: try fixture.project("水やり")) } else { #expect(store.submitCodeAutopilot()) }
        }
        try ask("いい感じに直して。")
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(VagueRequest.rewrites(in: store.autopilotFileEditContext?.initialInstruction).count == 1 && store.instruction.isEmpty)
        store.autopilotEnded(good: true, closed: false, projectID: project.id)
        store.autopilotFileEditContext = nil
        #expect(await reader.asked.count == 1)

        // Kept as it is: said, and nothing runs.
        try ask("1はB")
        #expect(fixture.messages(project.id).suffix(2) == ["1はB", "次のことは、いまのままにします。\n・「一覧の並び順はどうしますか？」の答え: 「いまのまま」"])
        #expect(store.autopilotFileEditContext == nil && AutopilotRequests.shared.pending == nil && store.chatAutopilot.preparing.isEmpty && store.instruction.isEmpty)
        // The other answer is a request of its own; the words of the question are no report of trouble.
        try ask("1はA")
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(store.autopilotFileEditContext?.initialInstruction.hasPrefix("前に聞かれたことへの答えです。次のとおりに変えてください。\n・「一覧の並び順はどうしますか？」の答え: 「名前順」") == true)
        #expect(await reader.asked.count == 1)
        store.autopilotEnded(good: true, closed: false, projectID: project.id)
        store.autopilotFileEditContext = nil
        // Anything else is planned as ever.
        try ask("一覧の文字を青にして")
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(store.autopilotFileEditContext?.initialInstruction.hasPrefix("一覧の文字を青にして") == true)
        #expect(await reader.asked.count == 1)
        store.autopilotEnded(good: true, closed: false, projectID: project.id)
        store.autopilotFileEditContext = nil
    }

    /// An answer in the chat goes to the project that asked, whichever mode is chosen; the sheet still asks before anything is written.
    @Test func anAnswerInTheChatGoesToTheProjectThatAsked() async throws {
        let (fixture, reader, project, _) = try app(.success(#"{"fixes":[],"questions":[{"question":"一覧の並び順はどうしますか？","options":["名前順","いまのまま"]},{"question":"落ちるときの知らせは要りますか？","options":["要る","いらない"]}]}"#))
        defer { fixture.close() }
        let store = fixture.store
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.contains("2. 落ちる") == true && !store.autopilotIsBusy })

        for (words, isAnswer) in [("1はA", true), ("2はA、1はB", true), ("こんにちは", false), ("1番好きな色は青です", false)] {
            store.instruction = words
            #expect(store.answersVagueRequest == isAnswer, "\(words)")
        }
        // All kept: no sheet, and nothing runs.
        store.instruction = "1はB、2はいらない"
        #expect(!store.chooseAutopilotDestination())
        #expect(store.chatAutopilot.choice == nil && store.instruction.isEmpty && !store.autopilotIsBusy)
        #expect(fixture.messages(fixture.chatID).last?.hasPrefix("次のことは、いまのままにします。\n") == true)

        let choice = try fixture.ask("1はB、2はA")
        #expect(choice.destination == .project(project.id) && choice.canStart && store.autopilotFileEditContext == nil)
        choice.choose(.new)
        #expect(!choice.canStart)   // the questions were about an app that is there
        choice.choose(.project(project.id))
        #expect(store.startChatAutopilot(choice))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        let text = try #require(store.autopilotFileEditContext?.initialInstruction), messages = fixture.messages(fixture.chatID)
        #expect(text.contains("「落ちるときの知らせは要りますか？」の答え: 「要る」") && !text.contains("一覧の並び順") && !text.contains("調べてわかったこと"))
        #expect(messages.contains { $0.contains("次のことは、いまのままにします。\n・「一覧の並び順はどうしますか？」の答え: 「いまのまま」\n\nおまかせで進めます。") })
        #expect(!messages.contains { $0.contains("原因を") })   // 「落ちる」 stands in the question, nobody reported it
        #expect(await reader.asked.count == 1)
        store.autopilotEnded(good: true, closed: false, projectID: project.id)
        store.autopilotFileEditContext = nil
    }

    /// Something is wrong, or something is named: the way these always went.
    @Test func requestsThatSayMoreAreNotRead() async throws {
        for words in ["落ちるので直して", "一覧の文字を大きくして", "名前で検索できるようにして"] { #expect(!CodeChatIntent.wantsOnlyBetter(words), "\(words)") }
        #expect(CodeChatIntent.wantsOnlyBetter("いい感じに直して"))
        let (fixture, reader, project, _) = try app(.success(Self.fixes))
        defer { fixture.close() }
        try send("一覧の文字を大きくして", to: project, fixture)
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        #expect(await reader.asked.isEmpty)
        fixture.store.autopilotEnded(good: true, closed: false, projectID: project.id)
        fixture.store.autopilotFileEditContext = nil
    }

    /// A brand new app is only planned; a word like 「落ちる」 in the first request is not investigated as a crash,
    /// since nothing has run yet to have crashed (2026-12-24, mutation testing: wa new app).
    @Test func aNewAppIsNotInvestigatedAsIfItHadAlreadyCrashed() async throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let store = fixture.store
        let choice = try fixture.ask("起動すると落ちるアプリを作って")
        #expect(choice.destination == nil)   // no linked project: not pre-selected (2026-12-26, A6)
        choice.choose(.new)
        #expect(store.startChatAutopilot(choice))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(!fixture.messages(fixture.chatID).contains { $0.contains("アプリが止まった原因を") })
    }

    /// 「続けて」 on an existing app carries on with the one request that was stopped; it is not cut into several again
    /// (2026-12-24, mutation testing: wa autopilot last).
    @Test func continuingAnExistingAppIsNotSplitIntoSeveralRequests() async throws {
        let reader = Reader([])
        let fixture = try Fixture(projects: [("天気", "")], model: reader)
        defer { fixture.close() }
        let store = fixture.store, project = try fixture.project("天気")
        // The project's last request, as if a run of it had already finished: 「続けて」 carries it on alone (.last),
        // not as several requests still waiting (.unfinished).
        if let index = store.library.records.firstIndex(where: { $0.id == fixture.chatID }) {
            store.library.records[index].autopilotProjectID = project.id
        }
        AutopilotRequests.shared.remembers("通知を直して。表示も直して。見た目も直して。", projectID: project.id)
        let choice = try fixture.ask("続けて")
        #expect(choice.continues)
        #expect(store.startChatAutopilot(choice))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        // Splitting asks the model first; carried on alone, nothing here ever needs to.
        #expect(await reader.asked.isEmpty)
        #expect(!fixture.messages(fixture.chatID).contains { $0.contains("件に分けました") })
    }

    /// 「1はB、2はA」 in a project's own CODE chat: what is remembered and said is the resolved answer, both the kept
    /// and the changed part (2026-12-24, mutation testing: wa asks code, wa code starting).
    @Test func codeAutopilotRemembersAndTellsBothKeptAndChanged() async throws {
        let (fixture, _, project, _) = try app(.success(#"{"fixes":[],"questions":[{"question":"一覧の並び順はどうしますか？","options":["名前順","いまのまま"]},{"question":"落ちるときの知らせは要りますか？","options":["要る","いらない"]}]}"#))
        defer { fixture.close() }
        let store = fixture.store
        store.library.select(project.id)
        store.workspaceMode = .code
        store.library.updateSelectedProject { $0.selectedModel = ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner) }
        store.instruction = "いい感じに直して。"
        #expect(store.submitCodeAutopilot())
        #expect(await fixture.waitFor { fixture.messages(project.id).last?.contains("2. 落ちる") == true })
        store.instruction = "1はB、2はA"
        #expect(store.submitCodeAutopilot())
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(AutopilotRequests.shared.asked(projectID: project.id).contains("「落ちるときの知らせは要りますか？」の答え: 「要る」"))
        #expect(fixture.messages(project.id).contains { $0.contains("次のことは、いまのままにします。\n・「一覧の並び順はどうしますか？」の答え: 「いまのまま」\n\nおまかせで進めます。") })
    }

    /// The same, chosen with AUTOPILOT instead of typed in the project's own chat (2026-12-24, mutation testing: wa asks autopilot).
    @Test func autopilotInProjectRemembersTheResolvedAnswer() async throws {
        let (fixture, _, project, _) = try app(.success(#"{"fixes":[],"questions":[{"question":"一覧の並び順はどうしますか？","options":["名前順","いまのまま"]},{"question":"落ちるときの知らせは要りますか？","options":["要る","いらない"]}]}"#))
        defer { fixture.close() }
        let store = fixture.store
        store.library.select(project.id)
        store.workspaceMode = .code
        store.library.updateSelectedProject { $0.selectedModel = ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner) }
        store.instruction = "いい感じに直して。"
        store.requestAutopilot(in: try fixture.project("水やり"))
        #expect(await fixture.waitFor { fixture.messages(project.id).last?.contains("2. 落ちる") == true })
        store.instruction = "1はB、2はA"
        store.requestAutopilot(in: try fixture.project("水やり"))
        #expect(await fixture.waitFor { store.autopilotFileEditContext != nil })
        #expect(AutopilotRequests.shared.asked(projectID: project.id).contains("「落ちるときの知らせは要りますか？」の答え: 「要る」"))
    }

    /// A failure while reading the code still remembers the words, so 「続けて」 can read from them again
    /// (2026-12-24, mutation testing: wv remember lost).
    @Test func aFailureStillRemembersTheWordsForWhenItContinues() async throws {
        struct Full: LocalizedError { var errorDescription: String? { "長すぎます" } }
        let (fixture, reader, project, _) = try app(.failure(Full()))
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.hasPrefix("コードを読む途中で失敗しました") == true })
        #expect(await reader.asked.count == 1)
        #expect(AutopilotRequests.shared.lastText[project.id] == "いい感じに直して。")
    }

    /// Read again from the words alone, the stored run is updated to just those words, not left as the old
    /// instruction with its now-useless rewrite lines; a failure right after keeps that update, since only
    /// 「なにも読まなかった」 forgets the run, not a failure (2026-12-24, mutation testing: wv run words).
    @Test func reReadingFromWordsAloneUpdatesTheStoredRun() async throws {
        let (fixture, reader, project, root) = try app(.success(Self.fixes), .failure(Self.lost), .failure(Self.lost), .failure(Self.lost))
        defer { fixture.close() }
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        fixture.restart()
        try Data("import SwiftUI\n\nstruct Row: View {\n    var body: some View {\n        Text(name)\n    }\n}\n".utf8)
            .write(to: root.appendingPathComponent("App/Row.swift"))
        try send("続けて", to: project, fixture)
        #expect(await fixture.waitFor { fixture.messages(fixture.chatID).last?.contains("起動し直しても途中で止まります。") == true })
        #expect(await reader.asked.count == 4)
        #expect(AutopilotRequests.shared.run(projectID: project.id)?.text == "いい感じに直して。")
    }

    /// No model chosen: the run itself says so.
    @Test func withoutAModelTheRunSaysSo() async throws {
        let fixture = try Fixture(projects: [("水やり", "")])
        defer { fixture.close() }
        let project = try fixture.project("水やり"), root = URL(fileURLWithPath: try #require(project.sourceLocation))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        try Data("IPHONEOS_DEPLOYMENT_TARGET = 18.0;".utf8).write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        try Data(Self.small.utf8).write(to: root.appendingPathComponent("Row.swift"))
        guard fixture.store.purposeSettings.chosen(.conversation) == nil else { return }   // a model is set on this Mac
        try send("いい感じに直して。", to: project, fixture)
        #expect(await fixture.waitFor { AutopilotRequests.shared.lastText[project.id] == "いい感じに直して。" && fixture.store.chatAutopilot.preparing.isEmpty })
        #expect(!fixture.messages(project.id).contains { $0.hasPrefix("どこをどう直すかは") })
        fixture.store.autopilotEnded(good: false, closed: false, projectID: project.id)
        fixture.store.autopilotFileEditContext = nil
    }
}

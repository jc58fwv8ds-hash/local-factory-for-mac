import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// A run the app ended in the middle of (2026-12-24, asked for in a chat and killed after the first file: the app came back
/// without a word about it, 「続けて」 was answered as talk, and with AUTOPILOT chosen everything was planned anew).
extension AutopilotConsumptionTests {
    private var plan: ArtifactCreationPlan {
        ArtifactCreationPlan(instruction: "メモを書けるようにして", targets: ["App/Memo.swift", "App/MemoSheet.swift", "App/ContentView.swift"]
            .map { ArtifactCreationTarget(relativePath: $0, instruction: "書く") })
    }

    /// Asked for in the chat, planned, `written` files of it saved, and then the app is gone.
    private func stopped(_ fixture: Fixture, written: Int?) async throws -> (project: ProjectRecord, plan: ArtifactCreationPlan) {
        let project = try fixture.project("買い物リスト")
        let choice = try fixture.ask("買い物リストにメモを書けるようにして")
        choice.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        #expect(fixture.store.startChatAutopilot(choice))
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        var plan = plan
        if let written {
            fixture.store.recordArtifactPlanStarted(plan, projectID: project.id)
            for target in plan.targets.prefix(written) {
                plan.markCompleted(relativePath: target.relativePath)
                fixture.store.recordArtifactPlanProgress(plan, projectID: project.id)
            }
        }
        fixture.restart()
        return (project, plan)
    }

    /// 「続けて」 as the screen stands after the start: the mode is CONVERSATION again.
    private func continues(_ fixture: Fixture) async throws -> FileEditContext {
        fixture.store.instruction = "続けて"
        #expect(fixture.store.carriesOnFromReport)
        let choice = try fixture.ask("続けて")
        #expect(choice.continues && choice.canStart && fixture.store.autopilotFileEditContext == nil)
        #expect(fixture.store.startChatAutopilot(choice))
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        return try #require(fixture.store.autopilotFileEditContext)
    }

    @Test func aRunStoppedBetweenItsFilesIsToldAndGoesOnWithTheRest() async throws {
        let fixture = try Fixture(projects: [("天気", ""), ("買い物リスト", "")])
        defer { fixture.close() }
        let (project, plan) = try await stopped(fixture, written: 1)
        let told = "前回、「買い物リストにメモを書けるようにして」の途中で Factory が終わりました。計画した 3 つのファイルのうち 1 つまで書いて、保存してあります。"
        #expect(fixture.messages(fixture.chatID).last == told + "AUTOPILOT で「続けて」と書けば、続きから進めます。")
        #expect(fixture.messages(project.id).last == told + "「続けて」と書けば、続きから進めます。")
        fixture.restart()
        #expect(fixture.messages(fixture.chatID).filter { $0.hasPrefix("前回、") }.count == 1)   // said once

        let context = try await continues(fixture)
        #expect(context.projectID == project.id && context.artifactPlan?.id == plan.id && context.artifactPlan?.completedPaths == ["App/Memo.swift"])
        #expect(context.initialInstruction.contains("買い物リストにメモを書けるようにして") && !context.initialInstruction.contains("続けて"))
        fixture.store.autopilotEnded(good: true, closed: false, projectID: project.id)
        #expect(AutopilotRequests.shared.run(projectID: project.id) == nil)
        fixture.restart()
        #expect(fixture.messages(fixture.chatID).filter { $0.hasPrefix("前回、") }.count == 1)
    }

    @Test func aRunStoppedAtItsCheckIsCheckedAndNotWrittenAgain() async throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let (project, plan) = try await stopped(fixture, written: 3)
        #expect(fixture.messages(fixture.chatID).last?.contains("全部書いて、保存してあります。") == true)
        // The check that failed took the plan off the project; the files are still known.
        fixture.store.library.records[1].project.artifactCreationPlan = nil
        let context = try await continues(fixture), root = try #require(project.sourceLocation)
        #expect(context.artifactPlan == nil && context.writtenFiles == plan.targets.map(\.relativePath))
        #expect(FileChangeAutopilot.hasPendingRepair(root: root))
        FileChangeAutopilot.setPendingRepair(false, root: root)
        fixture.store.autopilotEnded(good: false, closed: true, projectID: project.id)
    }

    @Test func aRunStoppedBeforeItsPlanStartsWithThePlan() async throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let (project, _) = try await stopped(fixture, written: nil)
        #expect(fixture.messages(fixture.chatID).last?.contains("まだ手を付けていません。") == true)
        let context = try await continues(fixture)
        #expect(context.artifactPlan == nil && context.writtenFiles.isEmpty && context.initialInstruction.contains("メモを書けるように"))
        fixture.store.autopilotEnded(good: false, closed: true, projectID: project.id)
    }

    /// The person closed the screen: it said so then, and the plan is kept for 「続けて」.
    @Test func aRunThatWasClosedGoesOnWithItsPlanAndIsNotToldTwice() async throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let project = try fixture.project("買い物リスト")
        let firstChoice = try fixture.ask("買い物リストにメモを書けるようにして")
        firstChoice.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        #expect(fixture.store.startChatAutopilot(firstChoice))
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        fixture.store.recordArtifactPlanStarted(plan, projectID: project.id)
        fixture.store.note("止めました。ここまでの変更は保存されています。「続けて」と書けば、続きから進めます。", to: project.id)
        fixture.store.autopilotEnded(good: false, closed: true, projectID: project.id)
        fixture.restart()
        #expect(!fixture.messages(fixture.chatID).contains { $0.hasPrefix("前回、") })
        #expect(try await continues(fixture).artifactPlan?.targets.count == 3)
        fixture.store.autopilotEnded(good: false, closed: true, projectID: project.id)
        fixture.store.autopilotFileEditContext = nil

        // Another request is planned on its own.
        let secondChoice = try fixture.ask("買い物リストの文字を大きくして")
        secondChoice.choose(.project(project.id))   // a name match alone no longer pre-selects (2026-12-25)
        #expect(fixture.store.startChatAutopilot(secondChoice))
        #expect(await fixture.waitFor { fixture.store.autopilotFileEditContext != nil })
        #expect(fixture.store.autopilotFileEditContext?.artifactPlan == nil)
        fixture.store.autopilotEnded(good: false, closed: true, projectID: project.id)
    }

    @Test func picturesThatWereNotReadYetAreAskedForAgain() throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let project = try fixture.project("買い物リスト")
        AutopilotRequests.shared.startsRun("この画面のように", chatID: fixture.chatID, pictures: 2, projectID: project.id)
        fixture.restart()
        #expect(fixture.messages(fixture.chatID).last?.hasSuffix("付けてもらった画像 2 枚は読み終わる前だったので、残っていません。画像を付けて、もう一度頼んでください。") == true)
        #expect(AutopilotRequests.shared.run(projectID: project.id) == nil)
        fixture.store.instruction = "続けて"
        #expect(!fixture.store.carriesOnFromReport)
    }

    /// Only right under the report, and only in the chat it was asked for in.
    @Test func continuingIsTalkOnceSomethingElseWasSaid() throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let store = fixture.store, report = "止めました。AUTOPILOT で「続けて」と書けば、続きから進めます。"
        store.instruction = "続けて"
        store.say(report, in: fixture.chatID)
        #expect(!store.carriesOnFromReport)   // nothing was ever built from here
        store.library.records[0].autopilotProjectID = try fixture.project("買い物リスト").id
        #expect(store.carriesOnFromReport)
        store.instruction = "続けて読める本を教えて"
        #expect(!store.carriesOnFromReport)
        store.instruction = "続けて"
        store.say("今日の天気は？", as: .user, in: fixture.chatID)
        store.say("晴れです。", in: fixture.chatID)
        #expect(!store.carriesOnFromReport)
    }

    @Test func inAProjectContinuingIsNotARequestOfItsOwn() async throws {
        let fixture = try Fixture(projects: [("買い物リスト", "")])
        defer { fixture.close() }
        let (project, plan) = try await stopped(fixture, written: 1)
        let store = fixture.store, root = try #require(project.sourceLocation)
        store.instruction = "続けて"
        store.requestAutopilot(in: try fixture.project("買い物リスト"))
        #expect(store.autopilotFileEditContext?.artifactPlan?.id == plan.id && store.instruction.isEmpty)
        #expect(store.autopilotFileEditContext?.initialInstruction.contains("メモを書けるように") == true)
        store.autopilotEnded(good: false, closed: true, projectID: project.id)
        store.autopilotFileEditContext = nil

        FileChangeAutopilot.setPendingRepair(true, root: root)
        store.instruction = "文字を大きくして"
        store.requestAutopilot(in: try fixture.project("買い物リスト"))
        #expect(store.autopilotFileEditContext?.artifactPlan == nil && !FileChangeAutopilot.hasPendingRepair(root: root))
        #expect(store.autopilotFileEditContext?.initialInstruction.contains("文字を大きくして") == true)
        store.autopilotEnded(good: false, closed: true, projectID: project.id)
    }

    @Test func theLastOneLeftOfASplitMessageIsTakenOffWhenItIsDone() {
        let requests = AutopilotRequests.shared, id = UUID()
        defer { requests.forgetUnfinished(projectID: id); requests.pending = nil }
        requests.request(all: ["一つ目を直して", "二つ目を直して"], projectID: id)
        requests.ended(projectID: id, good: true)
        requests.ended(projectID: id, good: false)
        #expect(requests.unfinished(projectID: id) == ["二つ目を直して"])
        requests.request(all: requests.unfinished(projectID: id), projectID: id)
        requests.ended(projectID: id, good: true)
        #expect(requests.unfinished(projectID: id).isEmpty)
    }
}

/// The run itself, from where the stopped one was.
@MainActor
struct ResumedRunTests {
    @Test func onlyTheFilesThatAreLeftAreWritten() async throws {
        let run = try await ScriptedRun(written: ["Second.swift": ["<<<<<<< いま\nlet second = 1\n=======\nlet second = 2\n>>>>>>> 変更後"]], checked: ["OK"], resuming: true)
        #expect(run.reports.first == "前回の続きから進めます。計画した 2 つのファイルのうち 1 つは書いてあります。残りの 1 つを作ります: Second.swift")
        #expect(await run.model.instructions(for: "First.swift").isEmpty)
        #expect(run.text("First.swift") == run.first && run.text("Second.swift") == "let second = 2\n" && run.good == true)
        #expect(run.reports.last?.contains("保存 2 件") == true)
    }

    @Test func aRunWithOnlyItsCheckLeftEndsWithIt() async throws {
        let run = try await ScriptedRun(written: [:], checked: [], writtenBefore: ["First.swift", "Second.swift"])
        #expect(run.reports.first?.hasPrefix("前回の続きから進めます。計画したファイルは全部書いてあるので") == true)
        #expect(run.good == true && run.reports.last == "できました。ビルドとテストに合格しました(保存 2 件、修正 0 回)。")
    }
}

import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24: the model's server ended while the second file of a plan was being written. Three seconds later the run was over with
/// 「案を作れませんでした(Backburnerへ接続できませんでした。…)」, its plan forgotten, and 「続けて」 was answered as ordinary talk.
@MainActor @Suite struct ModelStopTests {
    private static let lost = InferenceError.connectionFailed(.backburner, "応答を解析できません")
    private static let dead = Rem5Server.Failure.didNotStart("server.log")
    private static let change = "<<<<<<< いま\nlet first = 1\n=======\nlet first = 2\n>>>>>>> 変更後"
    private static let second = "<<<<<<< いま\nlet second = 1\n=======\nlet second = 2\n>>>>>>> 変更後"

    @Test func theFileIsWrittenAgainWhenTheModelIsBack() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.change], "Second.swift": [Self.second]], checked: ["OK", "OK"], lost: [3: Self.lost])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 2"))
        #expect(run.reports.contains("モデルが途中で止まりました。起動し直して、Second.swift を書き直します。"))
        #expect(!run.reports.contains { $0.contains("Backburner") })
    }

    /// Eden B (2026-12-26): a file's generation that stopped before any body arrived (emptyResponse) was not
    /// recognized by ModelStop at all, so it ended the run outright instead of restarting like a dropped connection.
    @Test func theFileIsWrittenAgainWhenTheBodyNeverArrived() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.change], "Second.swift": [Self.second]], checked: ["OK", "OK"],
                                        lost: [3: InferenceError.emptyResponse])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 2"))
        #expect(run.reports.contains("モデルが途中で止まりました。起動し直して、Second.swift を書き直します。"))
    }

    /// 「続けて」 goes on with the plan only when the run is closed, and only a message that says so opens the way for it.
    @Test func aModelThatDoesNotComeBackEndsTheRunWithAWayOn() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.change]], checked: ["OK"],
                                        lost: [3: Self.lost, 4: Self.dead, 5: Self.dead])
        #expect(run.good == false)
        #expect(run.closed == true)
        #expect(run.text("First.swift").contains("let first = 2"))
        let last = try #require(run.reports.last)
        #expect(last.contains("モデル(台本)"))
        #expect(last.contains("First.swift は保存してあります"))
        #expect(last.contains("まだ確かめていません"))
        #expect(last.contains("「続けて」と書けば"))
        #expect(!last.contains("Backburner"))
        #expect(!last.contains("。。"))
    }

    /// What is not there will not be there a moment later.
    @Test func aModelThatIsNotInstalledIsNotAskedAgain() async throws {
        let run = try await ScriptedRun(written: [:], checked: [], lost: [1: BackburnerServer.Failure.notInstalled])
        #expect(run.closed == true)
        #expect(!run.reports.contains { $0.contains("起動し直して、First") })
        #expect(run.reports.last?.contains("まだ変えていません") == true)
        #expect(run.text("First.swift") == run.first)
    }

    /// The question whether a change fits its step is not left out because of it, and nothing goes in unchecked.
    @Test func theCheckOfAStepIsAskedAgain() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": [Self.change]], checked: ["OK"], lost: [2: Self.lost])
        #expect(run.good == true)
        #expect(await run.model.questions.count == 1)
        #expect(run.reports.contains { $0.contains("もう一度確かめます") })
        let gone = try await ScriptedRun(steps: 1, written: ["First.swift": [Self.change]], checked: ["OK"], lost: [2: Self.lost, 3: Self.lost, 4: Self.lost])
        #expect(gone.closed == true)
        #expect(gone.text("First.swift") == gone.first)
    }

    @Test func aRepairIsAskedForAgain() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": [Self.change, "<<<<<<< いま\nlet first = 2\n=======\nlet first = 3\n>>>>>>> 変更後"]],
                                        checked: ["OK"], failingAfter: true, lost: [3: Self.lost])
        #expect(run.good == true)
        #expect(run.text("First.swift").contains("let first = 3"))
        // Three repairs, each stopped once, with no question about a step between them.
        let edits = [1, 2, 3, 4].map { "<<<<<<< いま\nlet first = \($0)\n=======\nlet first = \($0 + 1)\n>>>>>>> 変更後" }
        let long = try await ScriptedRun(steps: 1, written: ["First.swift": edits], checked: ["OK"], failures: 3, lost: [3: Self.lost, 5: Self.lost, 7: Self.lost])
        #expect(long.good == true)
        #expect(long.text("First.swift").contains("let first = 5"))
    }

    /// Each piece of work has its own tries: three stops in one run, none twice in a row.
    @Test func aModelThatCameBackIsStartedAgainTheNextTime() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.change], "Second.swift": [Self.second]], checked: ["OK", "OK"],
                                        lost: [1: Self.lost, 3: Self.lost, 5: Self.lost, 7: Self.lost])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 2"))
    }

    @Test func thePlanOfARequestIsAskedForAgain() {
        let autopilot = FileChangeAutopilot()
        let model = ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner)
        var reports: [String] = [], retries = 0, closed: Bool?
        autopilot.onReport = { reports.append($0) }
        autopilot.onEnded = { (_: Bool, isClosed: Bool) in closed = isClosed }
        for _ in 0..<3 { autopilot.planLost(Self.lost, model: model) { retries += 1 } }
        #expect(retries == ModelStop.maximumRestarts)
        #expect(closed == true)
        #expect(reports.last?.contains("ファイルは、まだ変えていません。「続けて」と書けば") == true)
    }

    @Test func whichErrorsAreAStop() {
        #expect(ModelStop.isOne(Self.lost))
        #expect(!ModelStop.isOne(CancellationError()))
        #expect(!ModelStop.mayComeBack(BackburnerServer.Failure.notInstalled))
        #expect(ModelStop.isOne(InferenceError.emptyResponse) && ModelStop.mayComeBack(InferenceError.emptyResponse))
        // Shown in a conversation, where nothing is asked again by itself.
        #expect(Self.lost.localizedDescription.contains("もう一度送ると"))
        #expect(!Self.lost.localizedDescription.contains("Backburner"))
    }
}

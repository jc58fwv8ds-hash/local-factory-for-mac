import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// 2026-12-23: nine repairs of the app's only screen did not go through; the run took the file out as 「この制作で作った」, wrote an
/// empty screen in its place and said 「できました」. It was there before the run; the project only had no Git that knew it.
@MainActor
struct KeepsExistingFilesTests {
    private func answers(_ count: Int) -> [String] {
        (1...count).map { "<<<<<<< いま\nlet first = \($0)\n=======\nlet first = \($0 + 1)\n>>>>>>> 変更後" }
    }

    @Test func aFileThatWasThereStaysHoweverOftenItsRepairFails() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": answers(12)], checked: ["OK"], failures: 40)
        #expect(run.good == false)
        #expect(run.text("First.swift").contains("let first = "))
        #expect(!FileManager.default.fileExists(atPath: run.root.appendingPathComponent(".harness-removed").path))
        let end = try #require(run.reports.last)
        // The number of repairs that were made, not the most there could have been.
        #expect(end.hasPrefix("3 回直しても通りませんでした。"))
        #expect(!run.reports.contains { $0.hasPrefix("できました") })
    }

    @Test func aNewFileThatKeepsBreakingTheBuildIsTakenOutAndTheEndSaysSo() async throws {
        let run = try await ScriptedRun(steps: 1, written: ["First.swift": [#"{"content":"let first = 1"}"#] + answers(8)], checked: ["OK"], creating: true)
        #expect(!FileManager.default.fileExists(atPath: run.root.appendingPathComponent("First.swift").path))
        #expect(FileManager.default.fileExists(atPath: run.root.appendingPathComponent(".harness-removed/First.swift").path))
        let end = try #require(run.reports.last)
        #expect(end.contains("外したもの: First.swift"))
        #expect(!end.hasPrefix("できました") && !end.contains("合格しました"))
    }

    @Test func whatWasTakenOutIsNotDone() {
        let verdict = RunVerdict(saved: 3, repairRounds: 4, removed: ["Screen.swift"])
        #expect(!verdict.isFullPass)
        #expect(verdict.message.contains("頼まれたことの一部が入っていません"))
        #expect(!verdict.message.hasPrefix("できました"))
    }
}

import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// 2026-12-23: a run that only had to change a title also opened the screen in a second way. The plan named that file only in
/// case, the writer rightly answered 「変更なし」, was told that its answer could not be used, and then changed something.
@MainActor
struct UnchangedAnswerTests {
    private static let unchanged = "変更なし"
    private static let changed = """
    <<<<<<< いま
    let first = 1
    =======
    let first = 2
    >>>>>>> 変更後
    """

    @Test func aRightlyUnchangedFileIsNotAskedForAgain() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged, Self.changed], "Second.swift": [Self.second]],
                                checked: ["1. first → 1 行目でそうなっている\n\nOK", "OK\n頼まれた変更が入っています。"])
        #expect(await run.model.instructions(for: "First.swift").count == 1)
        #expect(run.text("First.swift") == run.first)
        #expect(run.text("Second.swift") == "let second = 2\n")
        #expect(run.reports.contains("First.swift はすでに頼まれた形になっていたので、そのままにしました。"))
        #expect(run.reports.last == "できました。ビルドとテストに合格しました(保存 1 件、修正 0 回)。")
        #expect(!run.reports.contains { $0.contains("読めませんでした") })
        // Asked whether it is there already, with the file as it is; the change of the other file is asked as a change.
        let questions = await run.model.questions
        #expect(questions.count == 2 && questions.last?.hasPrefix("あるファイルへの変更が") == true)
        let question = try #require(questions.first)
        #expect(question.hasPrefix("あるファイルが、計画のこの段階で頼まれたとおりの形にすでになっているか"))
        #expect(question.contains("いまのファイル全文:\n" + run.first) && question.contains("一つ目の段階"))
    }

    @Test func aFileWithoutItsStepIsAskedForAgainWithWhatIsMissing() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged, Self.changed], "Second.swift": [Self.second]],
                                checked: ["MISSING: first がまだ 1 のままです。", "OK", "OK"])
        let asked = await run.model.instructions(for: "First.swift")
        #expect(asked.count == 2)
        #expect(asked.last?.contains("このファイルにまだ無いこと: first がまだ 1 のままです。") == true)
        #expect(asked.last.map { WriterRetry.marks.contains(where: $0.contains) } == true)   // with some freedom, not the same answer again
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
        #expect(run.reports.last?.hasPrefix("できました。") == true && run.reports.last?.contains("保存 2 件") == true)
    }

    @Test func aFileThatNeverChangesIsLeftOutAndNamed() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged, Self.unchanged], "Second.swift": [Self.second]],
                                checked: ["MISSING: first がまだ 1 のままです。", "OK"])
        #expect(await run.model.instructions(for: "First.swift").count == 2)
        #expect(run.text("Second.swift") == "let second = 2\n")
        #expect(!run.reports.contains { $0.contains("すでに頼まれた形") })
        #expect(run.reports.last?.contains("First.swift") == true)   // the end says what was left out
    }

    @Test func nothingChangedAtAllIsNotToldAsDone() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged, Self.unchanged], "Second.swift": [Self.unchanged]],
                                checked: ["MISSING: first がまだ 1 のままです。", "OK"])
        #expect(run.reports.last?.hasPrefix("First.swift に、頼まれたことの一部を入れられませんでした。") == true)
        #expect(run.good == false)
        #expect(await run.model.questions.count == 2)   // the second file is judged anew, whatever happened to the first
    }

    @Test func everyFileRightlyUnchangedIsToldAsAlreadyDone() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged], "Second.swift": [Self.unchanged]], checked: ["OK", "OK"])
        #expect(run.reports.last == "頼まれたことは、すでにできていました(ビルドとテストは通っています)。")
        #expect(run.good == true)
    }

    /// The repair before the request had done it as well; the end names the file this run changed.
    @Test func whatTheRepairAlreadyDidIsNotToldAsThereBefore() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.changed, Self.unchanged], "Second.swift": [Self.unchanged]],
                                checked: ["OK", "OK"], failingFirst: true)
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
        #expect(run.reports.contains("直して通るようになりました(修正 1 回)。頼まれたことに進みます。"))
        #expect(run.reports.last == "頼まれたことは、もう入っています。先に直した First.swift のほかに、変えたファイルはありません(ビルドとテストは通っています)。")
        #expect(run.good == true)
    }

    @Test func anAnswerOfTheCheckThatCannotBeReadIsNoPass() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged, Self.changed], "Second.swift": [Self.second]],
                                checked: ["たぶん大丈夫です", "OK", "OK"])
        let asked = await run.model.instructions(for: "First.swift")
        #expect(asked.count == 2 && asked.last?.contains("変更がない、または形式が崩れていた") == true)
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
    }

    /// A repair left unchanged is never 「already done」: the build still fails on that file.
    @Test func aRepairIsNotJudged() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.unchanged, Self.changed]], checked: ["OK"], repairing: true)
        #expect(await run.model.instructions(for: "First.swift").count == 2)
        #expect(await run.model.questions.isEmpty)
    }

    /// The same after the plan's files, while the plan is still there.
    @Test func aRepairAfterThePlanIsNotJudged() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.changed, Self.unchanged, Self.changedAgain], "Second.swift": [Self.second]],
                                checked: ["OK", "OK"], failingAfter: true)
        #expect(await run.model.questions.allSatisfy { $0.hasPrefix("あるファイルへの変更が") })
        #expect(run.text("First.swift").hasPrefix("let first = 3"))
        #expect(run.good == true)
    }

    private static let changedAgain = """
    <<<<<<< いま
    let first = 2
    =======
    let first = 3
    >>>>>>> 変更後
    """
    private static let second = """
    <<<<<<< いま
    let second = 1
    =======
    let second = 2
    >>>>>>> 変更後
    """
}

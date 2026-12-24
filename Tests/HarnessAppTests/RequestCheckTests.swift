import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24: a memo and a place were asked for. The repair of a build error took the new argument out of `store.add(…)` again, what
/// was typed went nowhere, and the run said 「できました」 (three runs of three).
@MainActor @Suite struct RequestCheckTests {
    private nonisolated static let request = "植物ごとにメモを書けるようにして。一覧にはメモの1行目を出して。"
    private static let change = "<<<<<<< いま\nlet first = 1\n=======\nlet first = 2\n>>>>>>> 変更後"
    private static let second = "<<<<<<< いま\nlet second = 1\n=======\nlet second = 2\n>>>>>>> 変更後"
    private static let secondAgain = "<<<<<<< いま\nlet second = 2\n=======\nlet second = 3\n>>>>>>> 変更後"
    private static func missing(_ asked: String = "一覧にメモの1行目を出す", fixing path: String = "Second.swift") -> String {
        #"{"checks":[{"asked":"メモを書く","path":"…","works":true},{"asked":"\#(asked)","path":"…","works":false}],"missing":"表示する行がない","fixes":[{"path":"\#(path)","change":"三つ目の値にする"}]}"#
    }

    // MARK: What is asked

    private func asks(_ request: String, trouble: Bool = false, files: [String: String] = ["App/List.swift": "struct List {}"]) throws -> Bool {
        let app = try CodeFolder(files)
        return RequestCheck.question(request: request, looksForTrouble: trouble, rootURL: app.root) != nil
    }

    @Test(arguments: [request, "いい感じに直して。", "登録した名前をあとから直せるようにして。", "QRコードを読み取れるようにして。", "合言葉のコードネームを出して。",
                      "間違えて消しても元に戻せるようにして。"])
    func aRequestForSomethingNewIsRead(_ request: String) throws { #expect(try asks(request)) }

    /// Asked whether something works that does, the model doubted it; asked about the code, it had wishes of its own.
    @Test(arguments: ["植物を追加しても一覧に出てこないので直して。", "「水をあげた」を押しても残り日数が変わらないので直して。", "表示がおかしいのを修正して。",
                      "コードを読みやすく整理して。", "リファクタリングして。", "ソースコードにコメントを付けて。", "見た目だけを変えて。もっと明るく。", "  "])
    func aRequestItCannotJudgeIsNot(_ request: String) throws { #expect(try !asks(request)) }

    @Test func onlyAnIPhoneAppThatFitsIsRead() throws {
        #expect(try !asks(Self.request, trouble: true))
        #expect(try !asks(Self.request, files: ["Tests/ListTests.swift": "struct ListTests {}"]))
        #expect(try !asks(Self.request, files: ["App/List.swift": String(repeating: "a", count: RequestCheck.maximumCodeCharacters)]))
        let mac = try CodeFolder(["App/List.swift": "struct List {}"], project: "MACOSX_DEPLOYMENT_TARGET = 15.0;")
        #expect(RequestCheck.question(request: Self.request, looksForTrouble: false, rootURL: mac.root) == nil)
    }

    @Test func theQuestionHoldsTheRequestAndTheWholeCode() throws {
        let app = try CodeFolder(["App/List.swift": "struct List {}", "App/Models/Plant.swift": "final class Plant {}"])
        let asked = try #require(RequestCheck.question(request: Self.request + "\n\nこのアプリの目的(…): 水やり", looksForTrouble: false, rootURL: app.root))
        #expect(asked.contains("依頼:\n" + Self.request + "\n\nいまのアプリ"))
        #expect(asked.contains("=== App/List.swift\nstruct List {}\n\n=== App/Models/Plant.swift\nfinal class Plant {}"))
        #expect(!asked.contains("程度の違い"))
        let look = try #require(RequestCheck.question(request: "ボタンを緑の色にして。", looksForTrouble: false, rootURL: app.root))
        #expect(look.contains("程度の違いは問わないでください"))
    }

    /// The files every new project starts with are not the app.
    @Test func theStartersFilesAreLeftOut() throws {
        var files = AppleAppStarterFiles.make(for: AppleAppScaffoldRequest(parentDirectoryPath: "/tmp", productName: "Plants", displayName: "植物"))
            .filter { $0.key.hasSuffix(".swift") }
        files["Plants/ContentView.swift"] = "struct ContentView: View { }"
        let app = try CodeFolder(files)
        let asked = try #require(RequestCheck.question(request: Self.request, looksForTrouble: false, rootURL: app.root))
        #expect(asked.contains("=== Plants/ContentView.swift") && !asked.contains("RemoteSession"))
    }

    /// What goes with a request to the writer is not something the person asked for; what their picture shows is.
    @Test func theWordsAreThePersonsOwn() {
        let notes = "\n\nこのアプリの目的(直すときもこれを外さないこと): 水やり\n\n同梱のモデル(なし)\n\nこのアプリが動く環境(iPhone):…"
        #expect(RequestCheck.words("一覧にも出して。\n\n(利用者のメッセージ全体: 登録できるようにして。一覧にも出して。)" + notes) == "一覧にも出して。")
        #expect(RequestCheck.words("ここを四角に。\n\n(利用者のメッセージ全体: 別の事)\n\n画面写真から読み取ったこと:\n丸いボタン\n\n調べてわかったこと:\n別の事" + notes)
            == "ここを四角に。\n\n画面写真から読み取ったこと:\n丸いボタン")
        #expect(RequestCheck.words("ここを四角に。\n\n画面写真から読み取ったこと:\n丸いボタン" + notes) == "ここを四角に。\n\n画面写真から読み取ったこと:\n丸いボタン")
        // An app without a purpose or bundled models has only the later ones.
        for note in ["同梱のモデル(なし)", "このアプリが動く環境(iPhone):…", "いまのコードを調べ直してわかったこと(上の…): 別の事"] {
            #expect(RequestCheck.words("ここを四角に。\n\n" + note) == "ここを四角に。")
        }
    }

    // MARK: What is answered

    @Test func theAnswerIsReadByWhatWorks() throws {
        #expect(RequestCheck.verdict(from: #"{"checks":[{"asked":"a","path":"b","works":true}],"missing":"","fixes":[]}"#) == .ok)
        #expect(RequestCheck.verdict(from: #"{"checks":[],"missing":"","fixes":[]}"#) == .ok)
        #expect(RequestCheck.verdict(from: Self.missing()) == .missing(asked: ["一覧にメモの1行目を出す"], fixes: [.init(path: "Second.swift", change: "三つ目の値にする")]))
        for broken in ["", "できています", #"{"checks":[{"asked":"a","path":"b","wor"#] { #expect(RequestCheck.verdict(from: broken) == .unreadable) }
    }

    @Test func aFixOutsideTheProjectIsLeftOut() throws {
        let fixes = [RequestCheck.Fix(path: "../other.swift", change: "a"), .init(path: "App/List.swift", change: "b")]
        let plan = try #require(RequestCheck.plan(fixes, request: Self.request, existingPaths: ["App/List.swift"]))
        #expect(plan.targets.map(\.relativePath) == ["App/List.swift"])
        #expect(plan.instruction == Self.request)
        #expect(RequestCheck.plan([fixes[0]], request: Self.request, existingPaths: ["App/List.swift"]) == nil)
        #expect(RequestCheck.plan([], request: Self.request, existingPaths: []) == nil)
    }

    // MARK: The run

    private func run(_ read: [String], first: [String] = [], second: [String] = [secondAgain], third: [String] = [], checked: [String] = Array(repeating: "OK", count: 6),
                     failures: Int = 0, failingWith: String? = nil, lost: [Int: any Error] = [:], instruction: String = request, breaking: String? = nil, isNew: Bool = false,
                     touching: (FileChangeAutopilot, Bool) -> Void = { _, _ in }) async throws -> ScriptedRun {
        let run = try await ScriptedRun(written: ["First.swift": [isNew ? #"{"content":"let first = 2\n"}"# : Self.change] + first, "Second.swift": [Self.second] + second, "Third.swift": third],
                                        checked: checked, iPhone: true, failures: failures, failingWith: failingWith, lost: lost, instruction: instruction, read: read,
                                        breaking: breaking, isNew: isNew, touching: touching)
        FileChangeAutopilot.setPendingRepair(false, root: run.root.path)
        return run
    }

    /// Several files to put right, each with its own words.
    private static func missing(fixing paths: [String]) -> String {
        #"{"checks":[{"asked":"一覧にメモの1行目を出す","path":"…","works":false}],"missing":"表示する行がない","fixes":["#
            + paths.map { #"{"path":"\#($0)","change":"\#($0) を直す"}"# }.joined(separator: ",") + "]}"
    }

    private static func edit(_ name: String, _ old: Int, _ new: Int) -> String { "<<<<<<< いま\nlet \(name) = \(old)\n=======\nlet \(name) = \(new)\n>>>>>>> 変更後" }

    @Test func whatIsMissingIsWrittenAndReadAgain() async throws {
        let run = try await run([Self.missing()])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 3"))
        #expect(run.reports.contains("ビルドとテストは通りましたが、頼まれたことのうち「一覧にメモの1行目を出す」が、まだできない形でした。Second.swift を直します。"))
        #expect(run.reports.last?.hasPrefix("できました") == true)
        #expect(run.plans.map { $0.targets.map(\.relativePath) } == [["Second.swift"]])
        #expect(await run.model.readings.count == 2)
        #expect(await run.model.readings.last?.contains("let second = 3") == true)
        #expect(await run.model.instructions(for: "Second.swift").last?.contains("三つ目の値にする") == true)
        #expect(!FileChangeAutopilot.hasPendingRepair(root: run.root.path))
    }

    /// The end says so, and 「続けて」 finds something to go on with.
    @Test func whatStaysMissingIsNotDone() async throws {
        let third = "<<<<<<< いま\nlet second = 3\n=======\nlet second = 4\n>>>>>>> 変更後"
        let run = try await ScriptedRun(written: ["First.swift": [Self.change], "Second.swift": [Self.second, Self.secondAgain, third]],
                                        checked: ["OK", "OK", "OK", "OK"], iPhone: true, instruction: Self.request, read: [Self.missing(), Self.missing(), Self.missing()])
        #expect(run.good == false)
        #expect(run.closed == false)
        #expect(run.text("Second.swift").contains("let second = 4"))
        #expect(run.plans.count == RequestCheck.maximumRounds)
        let last = try #require(run.reports.last)
        #expect(last.contains("「一覧にメモの1行目を出す」が、まだできないようです"))
        #expect(!last.contains("できました"))
        #expect(FileChangeAutopilot.hasPendingRepair(root: run.root.path))
        FileChangeAutopilot.setPendingRepair(false, root: run.root.path)
    }

    /// Nothing worth writing came with it: said, not passed over.
    @Test func missingWithoutAUsableFixIsSaid() async throws {
        let run = try await run([Self.missing(fixing: "../other.swift")])
        #expect(run.good == false)
        #expect(run.plans.isEmpty)
        #expect(run.reports.last?.contains("まだできないようです") == true)
        FileChangeAutopilot.setPendingRepair(false, root: run.root.path)
    }

    /// The writer had no usable answer for the fix: the app stays as it passed.
    @Test func aFixThatIsNotWrittenLeavesTheAppAsItPassed() async throws {
        let run = try await run([Self.missing()], second: ["<<<<<<< いま\nlet nothing = 1\n=======\nlet nothing = 2\n>>>>>>> 変更後"])
        #expect(run.good == false)
        #expect(run.text("Second.swift").contains("let second = 2"))
        #expect(run.reports.last?.contains("ビルドとテストは通りました(保存 2 件") == true)
        #expect(run.reports.last?.contains("まだできないようです") == true)
        #expect(!run.reports.contains { $0.contains("直しの前に戻しました") })
        FileChangeAutopilot.setPendingRepair(false, root: run.root.path)
    }

    @Test func anAnswerThatCannotBeReadIsSaid() async throws {
        let run = try await run(["はい、できています。"])
        #expect(run.good == true)
        #expect(run.reports.last?.contains("返事が読めませんでした") == true)
        #expect(run.reports.last?.contains("できました") == false)
    }

    @Test func aRequestItCannotJudgeEndsAsBefore() async throws {
        for request in ["植物を追加しても一覧に出てこないので直して。", "通知の音が鳴らない。鳴るようにして。", "すぐ落ちるようになった。落ちないようにして。",
                        "メモの保存を確かめるテストを足して。"] {
            let run = try await run([Self.missing()], instruction: request)
            #expect(run.good == true)
            #expect(await run.model.readings.isEmpty, "\(request)")
            #expect(run.reports.last?.hasPrefix("できました") == true)
        }
    }

    /// The model goes away while it reads: started again and asked again; gone for good, the rest is only this check.
    @Test func aModelThatStopsWhileReadingIsAskedAgain() async throws {
        let run = try await run([""])
        #expect(run.good == true)
        #expect(await run.model.readings.count == 2)
        let gone = try await self.run(["", "", ""])
        #expect(gone.good == false)
        #expect(gone.closed == true)
        #expect(gone.reports.last?.contains("ビルドとテストには通っています") == true)
    }

    /// 「すでにできていました」 rested on the check of each file against its step of the plan.
    @Test func nothingToChangeIsReadAsWell() async throws {
        func run(_ read: [String]) async throws -> ScriptedRun {
            try await ScriptedRun(written: ["First.swift": [Self.change, "変更なし"], "Second.swift": ["変更なし", Self.second]],
                                  checked: ["OK", "OK", "OK"], failingFirst: true, iPhone: true, instruction: Self.request, read: read)
        }
        let done = try await run([])
        #expect(done.reports.last?.contains("もう入っています") == true)
        #expect(await done.model.readings.count == 1)
        let missing = try await run([Self.missing()])
        #expect(missing.good == true)
        #expect(missing.text("Second.swift").contains("let second = 2"))
        #expect(!missing.reports.contains { $0.contains("もう入っています") })
        let left = try await run([Self.missing(fixing: "../other.swift")])
        #expect(left.good == false)
        #expect(left.reports.last?.contains("まだできないようです") == true)
        FileChangeAutopilot.setPendingRepair(false, root: left.root.path)
    }

    /// 「続けて」 after such an end: the project passes, so what is missing is all there is to do.
    @Test func goingOnWritesWhatWasMissing() async throws {
        let run = try await ScriptedRun(written: ["Second.swift": [Self.second]], checked: ["OK"], iPhone: true, writtenBefore: ["First.swift"],
                                        instruction: Self.request, read: [Self.missing()])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 2"))
        #expect(!FileChangeAutopilot.hasPendingRepair(root: run.root.path))
    }

    /// The fix breaks the build and no repair helps: the app goes back to what passed.
    @Test func fixesThatBreakTheBuildAreTakenBack() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.change], "Second.swift": [Self.second, Self.secondAgain]],
                                        checked: ["OK", "OK", "OK"], iPhone: true, failingWith: "Second.swift:1:5: error: cannot find 'one' in scope",
                                        instruction: Self.request, read: [Self.missing()], breaking: "let second = 3")
        #expect(run.good == false)
        #expect(run.text("Second.swift").contains("let second = 2"))
        #expect(run.text("First.swift").contains("let first = 2"))
        #expect(run.reports.contains("その直しはうまくいかなかったので、Second.swift を直しの前に戻しました。"))
        #expect(run.reports.last?.contains("ビルドとテストは通りました(保存 2 件") == true)
        #expect(run.reports.last?.contains("まだできないようです") == true)
        FileChangeAutopilot.setPendingRepair(false, root: run.root.path)
    }

    // MARK: What the fixes start from, and what they leave

    /// Rounds and a passing check are the run's own.
    @Test func everyRunStartsWithItsOwnRounds() async throws {
        let run = try await run([Self.missing()], touching: { autopilot, hasBegun in
            if !hasBegun { autopilot.requestFixes = RequestFixes(rounds: RequestCheck.maximumRounds) }
        })
        #expect(run.good == true && run.plans.count == 1)
    }

    @Test func aRunOutOfRepairsOnlySaysWhatIsMissing() async throws {
        let run = try await run([Self.missing()], touching: { autopilot, hasBegun in
            if hasBegun { autopilot.repairRounds = FileChangeAutopilot.maximumRepairRounds }
        })
        #expect(run.good == false && run.plans.isEmpty)
        #expect(run.reports.last?.contains("まだできないようです") == true)
    }

    /// A file this run made is there to be changed, not to be made once more.
    @Test func aFileMadeInTheRunIsPutRight() async throws {
        let run = try await run([Self.missing(fixing: "First.swift")], first: [Self.edit("first", 2, 3)], isNew: true)
        #expect(run.good == true)
        #expect(run.text("First.swift").contains("let first = 3"))
        #expect(await run.model.instructions(for: "First.swift").last?.hasPrefix("対象ファイル: ") == true)
    }

    /// The step of the fix is a new one: it is checked however often the file's first step was.
    @Test func aFixIsCheckedAgainstItsOwnStep() async throws {
        let run = try await run([Self.missing()], second: [Self.second, Self.second, Self.edit("second", 2, 3), Self.edit("second", 2, 4)],
                                checked: ["OK", "MISSING: まだです。", "MISSING: まだです。", "OK", "MISSING: 三つ目の値ではありません。", "OK"])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 4"))
        #expect(await run.model.questions.count == 6)
    }

    /// Nothing was to be changed for it: the passing check still holds, and what is missing is said.
    @Test func aFixThatChangesNothingEndsWithTheCheckThatPassed() async throws {
        let run = try await run([Self.missing()], second: ["変更なし"])
        #expect(run.good == false)
        #expect(await run.model.readings.count == 1)
        #expect(run.reports.last?.contains("まだできないようです") == true)
    }

    @Test func aFixInOneOfTwoFilesIsCheckedNotTakenBack() async throws {
        let run = try await run([Self.missing(fixing: ["Second.swift", "First.swift"])], first: ["変更なし"])
        #expect(run.good == true)
        #expect(run.text("Second.swift").contains("let second = 3"))
        #expect(await run.model.readings.count == 2)
    }

    /// Everything since the check that passed goes back: a file that was made, and one that was changed more than once.
    @Test func whatIsTakenBackIsAllOfIt() async throws {
        let run = try await run([Self.missing(fixing: ["Third.swift", "Second.swift"])],
                                second: [Self.edit("second", 2, 3), "<<<<<<< いま\nlet second = 3\n=======\nlet second = 3 // もう一度\n>>>>>>> 変更後"],
                                third: [#"{"content":"let third = 1\n"}"#], failingWith: "Second.swift:1:5: error: cannot find 'one' in scope", breaking: "let second = 3")
        #expect(run.good == false)
        #expect(run.reports.contains("Third.swift を直しました。"))
        #expect(!FileManager.default.fileExists(atPath: run.root.path + "/Third.swift"))
        #expect(run.text("Second.swift") == "let second = 2\n")
        #expect(run.reports.contains("その直しはうまくいかなかったので、Third.swift、Second.swift を直しの前に戻しました。"))
    }

    /// What a file still lacked before the fixes is told at the end all the same.
    @Test func aStepLeftOutBeforeIsStillNamed() async throws {
        let run = try await ScriptedRun(written: ["First.swift": ["変更なし", "変更なし", "変更なし", "変更なし"], "Second.swift": [Self.second]],
                                        checked: ["MISSING: まだ 1 のままです。", "OK", "OK"], iPhone: true, instruction: Self.request, read: [Self.missing(fixing: "First.swift")])
        #expect(run.good == false)
        #expect(run.reports.last?.contains("First.swift") == true)
        #expect(run.reports.last?.contains("まだできないようです") == true)
        FileChangeAutopilot.setPendingRepair(false, root: run.root.path)
    }

    /// The model is gone for good in the middle of the fixes: 「続けて」 goes on with them, so what is written stays.
    @Test func fixesStayWhenTheModelIsGone() async throws {
        let gone = InferenceError.connectionFailed(.backburner, "")
        let run = try await run([Self.missing(fixing: ["Second.swift", "First.swift"])], lost: [7: gone, 8: gone, 9: gone])
        #expect(run.good == false && run.closed == true)
        #expect(run.text("Second.swift").contains("let second = 3"))
        #expect(!run.reports.contains { $0.contains("直しの前に戻しました") })
    }

    /// This Mac could not check: that is no app to read, and fixes that nobody could check do not stay.
    @Test func withoutACheckThatPassedNothingIsRead() async throws {
        let full = "error: No space left on device"
        let first = try await run([Self.missing()], failures: 1, failingWith: full)
        #expect(await first.model.readings.isEmpty)
        #expect(first.reports.last?.contains("できました") == false)
        let later = try await run([Self.missing()], failingWith: full, breaking: "let second = 3")
        #expect(later.good == false)
        #expect(later.text("Second.swift").contains("let second = 2"))
        #expect(later.reports.last?.contains("まだできないようです") == true)
    }

    /// Errors of an earlier run, repaired before the request: that was the request.
    @Test func whatWasLeftOfAnEarlierRunIsToldAsThat() async throws {
        let run = try await ScriptedRun(written: ["First.swift": [Self.change]], checked: [], failingFirst: true, iPhone: true, instruction: Self.request, pending: true)
        #expect(run.good == true)
        #expect(run.reports.last?.contains("残っていた") == true)
    }
}

import Foundation
import Testing
@testable import HarnessCore

/// 「いい感じに直して」 (2026-12-24, real-use test 2: planned like any request it changed 223 lines in 7 files, took the delete button and
/// the stored plants away, said nothing about what it had decided and asked nothing).
struct VagueRequestTests {
    @Test(arguments: ["いい感じに直して", "いい感じに直して。", "もっと使いやすくして", "全体的にきれいにして。", "かっこよくして！", "改善して", "もう少し見やすくしてほしい",
                      "アプリをよくして", "デザインを整えて", "おまかせで仕上げて", "おしゃれな感じにして", "なんかいまいちなので、うまくやって", "UIを今風にして"])
    func aWishAlone(_ text: String) { #expect(VagueRequest.isVague(text)) }

    @Test(arguments: ["一覧の文字を大きくして", "一覧を見やすくして", "ボタンを押しやすくして", "植物を名前で検索できるようにして", "色をきれいにして", "続けて", "直して", "",
                      "メモを書けるようにして、いい感じに直して", "うまくうごかないので直して", "見た目だけ変えて", "Undoを使いやすくして", "Make it nicer",
                      "いい感じに直して。" + String(repeating: "もっと", count: 20)])
    func anythingNamedIsAnOrdinaryRequest(_ text: String) { #expect(!VagueRequest.isVague(text)) }

    // MARK: Reading the answer

    private static let row = "import SwiftUI\n\nstruct Row: View {\n    var body: some View {\n        Text(\"残り\\(days)日\")\n            .font(.caption)\n"
        + "        Button(\"水をあげた\") { onWater() }\n            .buttonStyle(.bordered)\n    }\n}\n"
    private static let form = "import SwiftUI\n\nstruct AddView: View {\n    var body: some View {\n        Form { Text(\"名前\") }\n            .padding(4)\n    }\n}\n"

    private struct Fix: Encodable { var path = "App/Row.swift", before = "            .font(.caption)", after = "            .font(.subheadline)" }
    private struct Asked: Encodable { var question = "一覧の並び順はどうしますか？", options = ["水やりが近い順", "名前順"] }
    private struct Answer: Encodable { var fixes: [Fix] = [], questions = [Asked()] }

    private func folder(_ more: [String: String] = [:]) throws -> CodeFolder {
        try CodeFolder(["App/Row.swift": Self.row, "App/AddView.swift": Self.form].merging(more) { $1 })
    }
    private func read(_ answer: Answer, in folder: CodeFolder, request: String = "いい感じに直して") throws -> VagueRequest.Reading {
        VagueRequest.reading(of: String(decoding: try JSONEncoder().encode(answer), as: UTF8.self), request: request, rootURL: folder.root)
    }

    @Test func theModelIsAskedWithTheWholeCodeAndOnlyForAnIPhoneApp() throws {
        let folder = try folder(["App/Tests/RowTests.swift": "let hidden = 1"])
        let question = try #require(VagueRequest.question("いい感じに直して", rootURL: folder.root))
        #expect(question.contains("=== App/Row.swift\n" + Self.row) && question.contains("=== App/AddView.swift\n") && !question.contains("hidden"))
        #expect(question.contains("依頼:\nいい感じに直して\n"))
        let mac = try CodeFolder(["App/Row.swift": Self.row], project: "MACOSX_DEPLOYMENT_TARGET = 14.0;")
        #expect(VagueRequest.question("いい感じに直して", rootURL: mac.root) == nil)
        let huge = try CodeFolder(["App/Row.swift": Self.row + String(repeating: "let a = 1\n", count: 6_001)])
        #expect(VagueRequest.question("いい感じに直して", rootURL: huge.root) == nil)
        // What every new app has from the start is not the person's app yet.
        let files = AppleAppStarterFiles.make(for: AppleAppScaffoldRequest(parentDirectoryPath: "/tmp", productName: "Plants", displayName: "植物"))
            .filter { $0.key.hasSuffix(".swift") }
        let untouched = try CodeFolder(files)
        #expect(VagueRequest.question("いい感じに直して", rootURL: untouched.root) == nil)
        let begun = try CodeFolder(files.merging(["Plants/Row.swift": Self.row]) { $1 })
        let short = try #require(VagueRequest.question("いい感じに直して", rootURL: begun.root))
        #expect(short.contains("=== Plants/Row.swift\n") && !short.contains("RemoteSession.swift"))
    }

    @Test func onlyTheRewritesThatAreNothingElseAreKept() throws {
        let folder = try folder()
        let reading = try read(Answer(fixes: [Fix(), Fix(before: "        Button(\"水をあげた\") { onWater() }", after: ""),
                                              Fix(path: " App/AddView.swift\n", before: "            .padding(4)", after: "            .padding(12)"),
                                              Fix(path: "App/Other.swift")]), in: folder)
        #expect(reading.rewrites.map(\.path) == ["App/Row.swift", "App/AddView.swift"])
        #expect(reading.questions == [VagueRequest.Question(question: "一覧の並び順はどうしますか？", options: ["水やりが近い順", "名前順"])])
    }

    /// The second one is read against the file as the first leaves it.
    @Test func twoRewritesOfOneFileFollowEachOther() throws {
        let folder = try folder()
        let button = "        Button(\"水をあげた\") { onWater() }\n            .buttonStyle(.bordered)"
        let both = Answer(fixes: [Fix(), Fix(before: button, after: button + "\n            .controlSize(.large)"), Fix(before: button, after: button + "\n            .controlSize(.large)")])
        let reading = try read(both, in: folder)
        #expect(reading.rewrites.map(\.changes) == [["小さい文字を大きくする"], ["「水をあげた」のボタンを大きくする"]])   // the third is the second again
        let instruction = VagueRequest.instruction("いい感じに直して", reading.rewrites)
        let written = try #require(VagueRequest.rewritten(Self.row, path: "App/Row.swift", by: instruction))
        #expect(written.contains(".font(.subheadline)") && written.contains(".controlSize(.large)"))
        #expect(VagueRequest.undone(written, path: "App/Row.swift", by: instruction) == Self.row)
        #expect(VagueRequest.rewritten(written, path: "App/Row.swift", by: instruction) == nil)
        #expect(VagueRequest.undone(Self.row, path: "App/Row.swift", by: instruction) == nil)
        #expect(VagueRequest.rewritten(Self.form, path: "App/AddView.swift", by: instruction) == nil)
    }

    /// The second stands on the lines of the first, so it goes first when both are taken out.
    @Test func rewritesAreTakenOutInTheOtherDirection() throws {
        let folder = try folder(), text = "        Text(\"残り\\(days)日\")\n            .font(.subheadline)"
        let reading = try read(Answer(fixes: [Fix(), Fix(before: text, after: text + "\n            .monospacedDigit()")]), in: folder)
        #expect(reading.rewrites.count == 2)
        let instruction = VagueRequest.instruction("いい感じに直して", reading.rewrites)
        let written = try #require(VagueRequest.rewritten(Self.row, path: "App/Row.swift", by: instruction))
        #expect(VagueRequest.undone(written, path: "App/Row.swift", by: instruction) == Self.row)
    }

    @Test func atMostThreeFilesSixtyLinesAndWhatAPlanCanCarry() throws {
        let names = ["A", "B", "C", "D"], files = Dictionary(uniqueKeysWithValues: names.map { ("App/\($0).swift", Self.form) })
        func fixes(_ names: [String]) -> [Fix] { names.map { Fix(path: "App/\($0).swift", before: "            .padding(4)", after: "            .padding(12)") } }
        let four = try folder(files)
        #expect(try read(Answer(fixes: fixes(names)), in: four).rewrites.map(\.path) == ["App/A.swift", "App/B.swift", "App/C.swift"])
        // 11 letters made bigger are 22 lines: a third time goes past 60.
        let small = (0..<11).map { "        Text(\"\($0)\")\n            .font(.caption)" }.joined(separator: "\n")
        let big = small.replacingOccurrences(of: ".caption", with: ".callout")
        let long = try folder(["App/A.swift": small, "App/B.swift": small, "App/C.swift": small])
        let lines = try read(Answer(fixes: ["A", "B", "C"].map { Fix(path: "App/\($0).swift", before: small, after: big) }), in: long)
        #expect(lines.rewrites.map(\.changedLines) == [22, 22])
        // Few lines, but long ones.
        let wide = "        Text(\"" + String(repeating: "あ", count: 1_000) + "\")\n            .padding(4)"
        let heavy = try folder(["App/A.swift": wide, "App/B.swift": wide])
        let characters = try read(Answer(fixes: ["A", "B"].map { Fix(path: "App/\($0).swift", before: wide, after: wide.replacingOccurrences(of: "(4)", with: "(8)")) }), in: heavy)
        #expect(characters.rewrites.map(\.path) == ["App/A.swift"])
    }

    @Test(arguments: ["水やり管理している植物は、だいたい何種類くらいいますか？", "水やり間隔はだいたい何日くらいの植物が多いですか？", "植物が何本くらい表示されますか？"])
    func aQuestionAboutHowThingsAreIsNotAsked(_ question: String) throws {
        let folder = try folder()
        #expect(try read(Answer(questions: [Asked(question: question), Asked()]), in: folder).questions.map(\.question) == ["一覧の並び順はどうしますか？"])
        #expect(try read(Answer(questions: [Asked(question: question)]), in: folder) == VagueRequest.nothingRead)
    }

    /// 「何日前に」 asks what is wanted.
    @Test(arguments: ["通知は何日前くらいに出してほしいですか？", "一度に何件くらい見えるようにしたいですか？", "いちばん見やすくしたいのはどこですか？"])
    func aQuestionAboutWhatIsWantedIs(_ question: String) throws {
        let folder = try folder()
        #expect(try read(Answer(questions: [Asked(question: question)]), in: folder).questions.map(\.question) == [question])
    }

    @Test func aQuestionMustBeOneAPersonCanAnswer() throws {
        let folder = try folder()
        let useless = [Asked(question: "水やりの間隔 besides 何を登録しますか？"), Asked(question: "变成どの色ですか？"), Asked(question: "색は？"), Asked(question: " "),
                       Asked(options: ["名前順"]), Asked(options: ["名前順", "名前順"]), Asked(options: ["名前順", ""]), Asked(options: ["A順", "B順", "C順", "D順"]), Asked(options: ["名前順", "顺序"])]
        #expect(try read(Answer(questions: useless), in: folder).questions == [VagueRequest.openQuestion])
        #expect(try read(Answer(questions: [Asked(), Asked()] + ["一", "二", "三"].map { Asked(question: "\($0)つ目は？") }), in: folder).questions.map(\.question)
                == ["一覧の並び順はどうしますか？", "一つ目は？", "二つ目は？"])
        // A word the app itself uses, or the person did.
        #expect(try read(Answer(questions: [Asked(question: "bordered のボタンにしますか？")]), in: folder).questions.count == 1)
        #expect(try read(Answer(questions: [Asked(question: "一覧を\n小さく\nしますか？")]), in: folder).questions.map(\.question) == ["一覧を 小さく しますか？"])
        for broken in ["", "いいですね", #"{"fixes":[]}"#] {
            #expect(VagueRequest.reading(of: broken, request: "いい感じに直して", rootURL: folder.root) == VagueRequest.nothingRead)
        }
    }

    // MARK: What is said

    @Test func theNoteSaysWhatIsDecidedAndWhatIsAsked() throws {
        let folder = try folder()
        let reading = try read(Answer(fixes: [Fix()], questions: [Asked(), Asked(question: "通知は要りますか？", options: ["要る", "いらない", "期限を過ぎた時だけ"])]), in: folder)
        #expect(VagueRequest.note("いい感じに直して。", reading) == """
        「いい感じに直して」だけでは決められないことがあるので、分けて進めます。
        自分で決めて直すこと(読みやすさと押しやすさだけ。機能や言葉は変えません):
        ・小さい文字を大きくする(Row.swift)

        決めてほしいこと(まだ変えていません):
        1. 一覧の並び順はどうしますか？
        　A: 水やりが近い順
        　B: 名前順
        2. 通知は要りますか？
        　A: 要る
        　B: いらない
        　C: 期限を過ぎた時だけ
        答えは「1はA」のように書いてください。
        """)
        let nothing = VagueRequest.note("いい感じに直して", try read(Answer(), in: folder))
        #expect(nothing.contains("\n自分で決めて直してよい所は見つからなかったので、まだ何も変えていません。\n") && nothing.hasSuffix(VagueRequest.footer))
        let unread = VagueRequest.note("いい感じに直して", VagueRequest.nothingRead)
        #expect(unread.contains("\nコードからは直す所を選べなかったので、まだ何も変えていません。\n") && !unread.contains("1. ") && !unread.contains(VagueRequest.footer))
        #expect(unread.hasSuffix("(例: 一覧の文字を大きくして)。"))
    }

    // MARK: The rewrites as a request

    @Test func theRequestCarriesItsLinesAsFarAsTheRun() throws {
        let folder = try folder()
        let reading = try read(Answer(fixes: [Fix(), Fix(path: "App/AddView.swift", before: "            .padding(4)", after: "            .padding(12)")]), in: folder)
        let instruction = VagueRequest.instruction("いい感じに直して。", reading.rewrites)
        // The queue cuts blank edges off, and the run adds what it knows about the app.
        for text in [instruction, instruction.trimmingCharacters(in: .whitespacesAndNewlines), instruction + "\n\nこのアプリの目的(参考): 水やり\n対象ファイル: 別の話"] {
            #expect(VagueRequest.rewrites(in: text) == reading.rewrites)
            #expect(VagueRequest.words(text) == "いい感じに直して。")
        }
        #expect(LookOnlyCheck.isAsked(instruction))
        #expect(VagueRequest.rewrites(in: nil).isEmpty && VagueRequest.rewrites(in: "いい感じに直して。").isEmpty)
        // Quoted under a request that names something, the lines are not its own.
        #expect(VagueRequest.rewrites(in: instruction.replacingOccurrences(of: "いい感じに直して。", with: "検索できるようにして。")).isEmpty)
        #expect(VagueRequest.words("検索できるようにして。") == "検索できるようにして。")
    }

    @Test func thePlanNeedsTheLinesInTheirFiles() throws {
        let folder = try folder()
        let reading = try read(Answer(fixes: [Fix(), Fix(path: "App/AddView.swift", before: "            .padding(4)", after: "            .padding(12)")]), in: folder)
        let instruction = VagueRequest.instruction("いい感じに直して", reading.rewrites)
        let plan = try #require(VagueRequest.plan(for: instruction, rootURL: folder.root))
        #expect(VagueRequest.rewrites(in: plan.instruction) == reading.rewrites)
        #expect(plan.targets.map(\.relativePath) == ["App/Row.swift", "App/AddView.swift"])
        #expect(plan.targets.map(\.instruction) == ["小さい文字を大きくする", "詰まった余白を広げる"])
        #expect(VagueRequest.plan(for: "いい感じに直して", rootURL: folder.root) == nil)
        try Data(Self.form.replacingOccurrences(of: "(4)", with: "(5)").utf8).write(to: folder.root.appendingPathComponent("App/AddView.swift"))
        #expect(VagueRequest.plan(for: instruction, rootURL: folder.root) == nil)
    }
}

import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-23: 「機能は変えないで」, and the new design came without deleting by swipe, with a stepper for the slider and other words.
struct LookOnlyCheckTests {
    private let screen = """
    struct Shelf: View {
        // Button("古いボタン")
        var body: some View {
            List {
                ForEach(books) { book in
                    HStack {
                        Image(systemName: "book")
                        Text("\\(book.title)（\\(book.pages.formatted())ページ）").font(.title)
                        Button("読んだ") { book.read() }.buttonStyle(.borderedProminent)
                    }
                    .swipeActions { Button("削除", role: .destructive) { remove(book) } }
                }
            }
            .navigationTitle("本棚")
        }
    }
    #Preview { Shelf(title: "見本") }
    """

    private func lost(_ changes: [(String, String)], elsewhere: [(before: String, after: String)] = []) -> [String] {
        LookOnlyCheck.lost(before: screen, after: changes.reduce(screen) { $0.replacingOccurrences(of: $1.0, with: $1.1) }, elsewhere: elsewhere)
    }

    /// 2026-12-25 mutation audit: `isAsked` was only ever tried with 「見た目だけ」; the two synonyms had no test of their own.
    @Test(arguments: ["見た目だけ変えて", "外観だけ変えて", "デザインだけ変えて"])
    func eachSynonymForTheLookTriggersTheCheck(request: String) { #expect(LookOnlyCheck.isAsked(request)) }

    @Test func anotherLookLosesNothing() {
        #expect(lost([(".font(.title)", ".font(.custom(\"HiraMinProN-W3\", size: 24)).foregroundStyle(Color(\"Ink\"))"), (".buttonStyle(.borderedProminent)", ".lookButton()"),
                      ("systemName: \"book\"", "systemName: \"book.closed\""), ("\\(book.title)", "\\(book.name)"), ("見本", "例"), ("// Button(\"古いボタン\")", "")]).isEmpty)
    }

    @Test func aPartOrWordThatIsGoneIsNamed() {
        #expect(lost([("List {", "ScrollView {")]) == ["List"])
        #expect(lost([(".swipeActions { Button(\"削除\", role: .destructive) { remove(book) } }", "")]) == ["Button", ".swipeActions", "「削除」"])
        #expect(lost([("読んだ", "読了")]) == ["「読んだ」"])
        #expect(lost([("ページ", "p")]) == ["「\\()（\\()ページ）」"])
    }

    @Test func whatMovedToAnotherFileOfTheRunIsNotLost() {
        let button = "Button(\"読んだ\") { book.read() }"
        #expect(lost([(button, "ReadButton(book)")], elsewhere: [("", "struct ReadButton: View { var body: some View { \(button) } }")]).isEmpty)
        #expect(lost([(button, "ReadButton(book)")], elsewhere: [("let a = 1", "let a = 2")]) == ["Button", "「読んだ」"])
    }

    @Test func textsAreReadWithWhatIsInsideThem() {
        #expect(LookOnlyCheck.words(in: #"Text(done ? "済み \(count(of: "本", in: list)) 冊" : "まだ") // "後で""#) == ["本", "済み \\() 冊", "まだ"])
        #expect(LookOnlyCheck.words(in: "let a = \"\"\"\n長い\"文\"\n\"\"\"\nlet b = \"短い\\\"文\"") == ["\n長い\"文\"\n", "短い\\\"文"])
    }

    @Test func onlyARequestForTheLookIsCheckedAtTheEnd() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("look-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(screen.replacingOccurrences(of: "List {", with: "VStack {").utf8).write(to: root.appendingPathComponent("Shelf.swift"))
        func found(_ request: String?) -> [BuildFailureDiagnostic] {
            LookOnlyCheck.diagnostics(request: request, rootURL: root, savedFiles: ["Shelf.swift"], before: { _ in screen })
        }
        #expect(found("色を変えて。\n" + LookOnlyCheck.mark).map(\.relativePath) == ["Shelf.swift"])
        #expect(found("見た目だけ変えて").first?.message.contains(": List。") == true)
        #expect(found("一覧をやめて縦に並べて").isEmpty && found(nil).isEmpty)
    }
}

/// The same in a run: the writer is told what is gone, and a file that keeps losing it stays as it was.
@MainActor
struct LookOnlyRunTests {
    private static let before = "struct A { let a = Button(\"読んだ\") }"
    private static let other = "{\"content\":\"\"}"
    private func edit(_ after: String) -> String { "<<<<<<< いま\n\(Self.before)\n=======\n\(after)\n>>>>>>> 変更後" }

    @Test func aChangeThatTakesAPartAwayIsWrittenAgainWithoutAskingTheChecker() async throws {
        let run = try await ScriptedRun(first: Self.before, steps: 1, written: ["First.swift": [edit("struct A { let a = Color.red }"), edit("struct A { let a = Button(\"読んだ\").red() }")]],
                                        checked: ["OK"], instruction: "色を変えて。" + LookOnlyCheck.mark)
        #expect(run.good == true)
        #expect(run.text("First.swift").hasPrefix("struct A { let a = Button(\"読んだ\").red() }"))
        let told = await run.model.instructions(for: "First.swift"), asked = await run.model.questions
        #expect(told.count == 2 && told.last?.contains("無くなっています: Button、「読んだ」") == true)
        #expect(asked.count == 1)
    }

    @Test func withoutSuchARequestThePartMayGo() async throws {
        let run = try await ScriptedRun(first: Self.before, steps: 1, written: ["First.swift": [edit("struct A { let a = Color.red }")]], checked: ["OK"])
        #expect(run.good == true && run.text("First.swift").hasPrefix("struct A { let a = Color.red }"))
    }
}

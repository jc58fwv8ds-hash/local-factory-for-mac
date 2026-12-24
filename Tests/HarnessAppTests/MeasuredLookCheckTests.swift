import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24: the card, the button and the tag were there, the red 「2日遅れ」 was still bold, and the step's check said OK.
struct MeasuredLookCheckTests {
    private static let request = "雰囲気を取り入れて。\n- カード: 影なし\n- 文字の .font(…) は Look.heading にする。" + DesignTaste.noBold + "。\n" + DesignTaste.lookFileMark + "\nenum Look {}"
    private let screen = """
    import SwiftUI
    struct Shelf: View {
        // 前は .bold() だった
        var body: some View {
            List {
                Text("本").font(Look.heading) // .shadow(radius: 2)
                Text("遅れ").foregroundStyle(.red)
                Image(systemName: "star").font(.title).foregroundStyle(.yellow)
                Image(systemName: "leaf")
                    .foregroundStyle(.green)
                    .font(.system(size: 40))
                Button("読んだ") {}.lookButton()
            }
            .lookScreen()
            .navigationTitle("本棚")
        }
    }
    #Preview { Text("見本").bold().font(.title) }
    """

    private func left(_ old: String, _ new: String, request: String = request, path: String = "App/Shelf.swift") -> String? {
        MeasuredLookCheck.left(request: request, path: path, text: screen.replacingOccurrences(of: old, with: new))
    }

    @Test func aScreenInTheMeasuredLookHasNothingLeft() { #expect(left("", "") == nil) }

    @Test(arguments: [
        ("(.red)", "(.red).bold()", "「Text(\"遅れ\").foregroundStyle(.red).bold()」(太字を外す)"), ("(.red)", "(.red).fontWeight(late ? .semibold : .regular)", "(太字を外す)"),
        ("Look.heading)", ".system(size: 20, weight: .bold))", "(太字を外す)"), ("Look.heading)", ".title2)", "「Text(\"本\").font(.title2)」(Look.heading、"),
        ("Look.heading)", "Look.heading).shadow(radius: 4)", "(影を外す)"), (".lookButton()", ".buttonStyle(.borderedProminent)", "(.lookButton() にする)"),
        ("(.red)", "(late ? .red : .green)", "(色を外す)"), (".lookScreen()", ".padding()", ".lookScreen() がない"),
    ])
    func whatIsLeftOfTheOldLookIsNamed(_ old: String, _ new: String, _ said: String) {
        let left = left(old, new)
        #expect(left?.contains(said) == true, "\(left ?? "nothing")")
    }

    @Test func onlyWhatTheRequestAsksForIsLookedFor() {
        #expect(left("(.red)", "(.red).bold()", request: "雰囲気を取り入れて。" + DesignTaste.noBold) == nil)
        #expect(left("(.red)", "(.red).bold().shadow(radius: 2)", request: "雰囲気を取り入れて。\n" + DesignTaste.lookFileMark) == nil)
        for path in ["App/Look.swift", "AppTests/ShelfTests.swift", "App/Shelf.md"] { #expect(left("(.red)", "(.red).bold()", path: path) == nil) }
        #expect(left("import SwiftUI", "import Foundation") == nil)
    }

    /// 2026-12-25 mutation audit: `left()` caps its message at 8 findings; raising that cap to 80 still passed every
    /// existing test, since none of them ever put 9 distinct violations in one file.
    @Test func aNinthRestIsNotNamedOnlyTheFirstEight() {
        let many = (1...9).map { "Text(\"\($0)\").bold()" }.joined(separator: "\n")
        let said = MeasuredLookCheck.left(request: Self.request, path: "App/Shelf.swift",
                                          text: "import SwiftUI\n" + many)
        for number in 1...8 { #expect(said?.contains("「Text(\"\(number)\").bold()」(太字を外す)") == true, "\(said ?? "nothing")") }
        #expect(said?.contains("「Text(\"9\").bold()」(太字を外す)") == false, "\(said ?? "nothing")")
    }

    @Test func theRequestOfAMeasuredPictureIsRecognised() throws {
        let page = try DrawnPage().picture(), bold = try DrawnPage(headingFont: "HiraginoSans-W6").picture()
        let request = try #require(DesignTaste.measure([page])).request(usesSwiftUI: true)
        #expect(left("(.red)", "(.red).bold().shadow(radius: 2)", request: request)?.contains("(太字を外す)、") == true)
        #expect(left("(.red)", "(.red).bold()", request: try #require(DesignTaste.measure([bold])).request(usesSwiftUI: true)) == nil)
        // The settings for a list's row go with the card: a step of their own was left out.
        #expect(request.contains(".listRowBackground(Color.clear).listRowSeparator(.hidden)") && !request.contains("lookRow"))
    }
}

/// The same in a run: the writer is told, and a file that keeps a rest of the old look is saved, repaired once and told at the end.
@MainActor
struct MeasuredLookRunTests {
    private static let before = "import SwiftUI\nlet a = Text(\"本\").bold()"
    private static let asked = "雰囲気を取り入れて。" + DesignTaste.noBold + "。\n" + DesignTaste.lookFileMark
    private func edit(_ after: String) -> String { "<<<<<<< いま\nlet a = Text(\"本\").bold()\n=======\n\(after)\n>>>>>>> 変更後" }

    @Test func aRestOfTheOldLookIsWrittenAgainWithoutAskingTheChecker() async throws {
        let run = try await ScriptedRun(first: Self.before, steps: 1, written: ["First.swift": [edit("let a = Text(\"本\").bold().lookTag()"), edit("let a = Text(\"本\").lookTag()")]],
                                        checked: ["OK"], instruction: Self.asked)
        #expect(run.good == true)
        #expect(run.text("First.swift").contains("let a = Text(\"本\").lookTag()"))
        let told = await run.model.instructions(for: "First.swift"), asked = await run.model.questions
        #expect(told.count == 2 && told.last?.contains("「let a = Text(\"本\").bold().lookTag()」(太字を外す)") == true)
        #expect(asked.count == 1)
    }

    /// `repairs`: what the repair at the end answers, the first time and when asked again.
    private func runLeavingBold(_ repairs: [String]) async throws -> ScriptedRun {
        try await ScriptedRun(first: Self.before, steps: 1, written: ["First.swift": (1...3).map { edit("let a = Text(\"本\").bold().lookTag(\($0))") } + repairs],
                              checked: ["OK", "OK"], instruction: Self.asked)
    }

    private func repair(_ after: String) -> String { edit(after).replacingOccurrences(of: ".bold()\n=======", with: ".bold().lookTag(3)\n=======") }

    @Test func aRestThatStaysIsRepairedAtTheEnd() async throws {
        let run = try await runLeavingBold([repair("let a = Text(\"本\").lookTag(3)")])
        #expect(run.text("First.swift").contains("let a = Text(\"本\").lookTag(3)") && run.good == true)
        #expect(run.reports.last?.hasPrefix("できました。") == true, "\(run.reports)")
    }

    @Test(arguments: [false, true]) func aRestThatCannotBeRepairedIsToldAtTheEnd(_ answers: Bool) async throws {
        let run = try await runLeavingBold(answers ? [repair("let a = Text(\"本\").bold().lookTag(4)")] : [edit("let a = 1"), edit("let a = 1"), edit("let a = 1")])
        #expect(run.text("First.swift").contains(".bold().lookTag(\(answers ? 4 : 3))") && run.good == true)
        #expect(run.reports.last?.contains("できました") == false)
        #expect(run.reports.last?.contains("直りきらなかった所: First.swift（" + MeasuredLookCheck.opening) == true, "\(run.reports)")
        #expect(run.reports.filter { $0.contains("困る所が First.swift にある") }.count == 1)
    }
}

import Foundation
import Testing
@testable import HarnessCore

/// 2026-12-24: 「いい感じに直して」 wrote seven files anew, deleting was gone from the app, and 「できました」 said nothing of it.
@Suite struct LostFunctionCheckTests {
    private static let row = (path: "App/PlantRowView.swift", text: """
    struct PlantRowView: View {
        let plant: Plant
        let onDelete: (Plant) -> Void
        var body: some View {
            Text(plant.name)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { onDelete(plant) } label: { Label("削除", systemImage: "trash") }
                }
        }
    }
    """)
    private static let list = (path: "App/ContentView.swift", text: """
    struct ContentView: View {
        var body: some View {
            List(plants) { PlantRowView(plant: $0) { plantToDelete = $0 } }
                .confirmationDialog("「\\(name)」を削除しますか？", isPresented: $asks) {
                    Button("削除", role: .destructive) { context.delete(plant) }
                }
                .toolbar { Button("追加") { adds = true } }
                .navigationTitle("植物")
        }
    }
    """)
    private static let plain = (path: "App/ContentView.swift", text: "struct ContentView: View { var body: some View { List(plants) { PlantRowView(plant: $0) } } }")
    private static let plainRow = (path: "App/PlantRowView.swift", text: "struct PlantRowView: View { let plant: Plant\n var body: some View { Text(plant.name) } }")

    private func view(_ code: String) -> (path: String, text: String) {
        ("App/ContentView.swift", "struct ContentView: View {\n    var body: some View {\n        List { rows }\n            \(code)\n    }\n}")
    }

    /// Both halves are quoted, first the one that did it; that is the file it is put back into.
    @Test func deletingThatIsGoneIsPutBackWhereItWasDone() throws {
        let found = LostFunctionCheck.findings(before: [Self.row, Self.list].map { ($0.path, $0.text) }, after: [Self.plainRow, Self.plain].map { ($0.path, $0.text) })
        #expect(found.map(\.name) == ["削除"] && found.map(\.path) == ["App/ContentView.swift"])
        let code = try #require(found.first).code
        let dialog = try #require(code.range(of: ".confirmationDialog(")), swipe = try #require(code.range(of: ".swipeActions(edge: .trailing)"))
        #expect(dialog.lowerBound < swipe.lowerBound)
        #expect(code.contains("context.delete(plant)") && code.contains("onDelete(plant)"))
        #expect(!code.contains("navigationTitle") && !code.contains("追加") && code.components(separatedBy: "Button(").count == 3)
        #expect(found[0].message.contains("「削除」が、アプリのどこからもできなくなっています") && found[0].message.hasSuffix(code))
    }

    @Test func whatIsStillOfferedIsNotLost() {
        func lost(_ now: (path: String, text: String)...) -> [String] {
            LostFunctionCheck.findings(before: [(Self.row.path, Self.row.text), (Self.list.path, Self.list.text)], after: now).map(\.name)
        }
        #expect(lost(Self.plainRow, Self.list).isEmpty)
        #expect(lost(Self.plainRow, Self.plain, ("App/Detail.swift", "struct Detail: View { var body: some View { Button(role: ButtonRole.destructive) { remove() } label: { icon } } }")).isEmpty)
        #expect(lost(Self.plainRow, view(".onTapGesture { }.toolbar { Button(\"この植物を消す\") { context.delete(plant) } }")).isEmpty)
        // Only a comment, or an animation of the same word, offers nothing.
        #expect(lost(Self.plainRow, view("// 削除 .onDelete\n            .animation(.default)")) == ["削除"])
    }

    @Test(arguments: [("削除", ".onDelete(perform: remove)"), ("検索", ".searchable(text: $word)"), ("共有", ".toolbar { ShareLink(item: list) }"),
                      ("共有", ".sheet(isPresented: $shares) { Sheet(UIActivityViewController(activityItems: [list], applicationActivities: nil)) }"),
                      ("写真を選ぶ", ".toolbar { PhotosPicker(\"写真\", selection: $photo) }"), ("写真を選ぶ", ".photosPicker(isPresented: $picks, selection: $photo)"),
                      ("写真を選ぶ", ".sheet(isPresented: $picks) { Camera(UIImagePickerController()) }"), ("写真を選ぶ", ".sheet(isPresented: $picks) { Camera(PHPickerViewController(configuration: one)) }"),
                      ("引き下げて更新", ".refreshable { await load() }"), ("並べ替え", ".onMove(perform: move)"),
                      ("通知", ".task { try? await UNUserNotificationCenter.current().add(request) }")])
    func eachFunctionIsKnownByItsCode(name: String, code: String) throws {
        let had = view(code), gone = view(".padding()")
        let found = LostFunctionCheck.findings(before: [had], after: [gone])
        #expect(found.map(\.name) == [name])
        #expect(code.contains(try #require(found.first).code))
        #expect(LostFunctionCheck.findings(before: [had], after: [had]).isEmpty)
        #expect(LostFunctionCheck.findings(before: [gone], after: [had]).isEmpty)
        #expect(LostFunctionCheck.findings(before: [gone], after: [gone]).isEmpty)
    }

    @Test(arguments: [(".searchable(text: $word)", "TextField(\"名前で検索\", text: $word)"), (".searchable(text: $word)", "TextField(\"植物を探す\", text: $word)"),
                      (".refreshable { await load() }", ".toolbar { Button(\"更新\") { load() } }"), (".refreshable { await load() }", ".toolbar { Button(\"もう一度読み込みます\") { load() } }"),
                      (".onMove(perform: move)", ".toolbar { Button(\"並べ替え\") { } }"), (".onMove(perform: move)", ".toolbar { Menu(\"並び順\") { } }"),
                      (".toolbar { ShareLink(item: list) }", ".toolbar { Button(\"共有\") { share() } }"), (".onDelete(perform: remove)", ".toolbar { Button(\"消去\") { } }")])
    func aWordForItCountsAsTheFunction(before: String, after: String) {
        #expect(LostFunctionCheck.findings(before: [view(before)], after: [view(after)]).isEmpty)
    }

    @Test func aLongPieceOfCodeIsCut() throws {
        let long = view(".swipeActions { Button(role: .destructive) { \(String(repeating: "remove(plant); ", count: 300)) } label: { icon } }")
        #expect(try #require(LostFunctionCheck.findings(before: [long], after: [view("")]).first).code.count == 1_500)
    }

    /// The whole app is compared, and of the words only what the user wrote: what every request carries about the project
    /// speaks of deleting too.
    @Test func onlyWhatThisRunTookAwayUnasked() throws {
        let folder = try CodeFolder([Self.plain.path: Self.plain.text, Self.plainRow.path: Self.plainRow.text])
        func found(_ request: String?, saved: [String] = [Self.plain.path, Self.plainRow.path], known: Bool = true) -> [String] {
            LostFunctionCheck.diagnostics(request: request, rootURL: folder.root, savedFiles: saved) { path in
                known ? [Self.row, Self.list].first { $0.path == path }?.text : nil
            }.map(\.relativePath)
        }
        let purpose = "\n\nこのアプリの目的(直すときもこれを外さないこと。): 植物を登録し、不要になったら削除できる。"
        #expect(found("いい感じに直して。" + purpose) == [Self.list.path] && found(nil) == [Self.list.path])
        #expect(found("植物の削除はいらない。" + purpose).isEmpty && found("消すボタンを外して。").isEmpty)
        #expect(found("見た目だけを変えて。" + purpose).isEmpty)
        #expect(found("いい感じに直して。", saved: []).isEmpty && found("いい感じに直して。", known: false).isEmpty)
        #expect(found("いい感じに直して。", saved: [Self.plainRow.path]) == [Self.row.path])
    }
}

/// The same in a run.
@MainActor struct LostFunctionRunTests {
    private static let list = "struct Plants: View { var body: some View { List { rows.onDelete(perform: remove) } } }"
    private static let anew = "struct Plants: View { var body: some View { List { rows.padding() } } }"
    private func edit(_ old: String, _ new: String) -> String { "<<<<<<< いま\n\(old)\n=======\n\(new)\n>>>>>>> 変更後" }

    /// Asked for once more in the file that had it; still gone at the end, the app is not called done without a word.
    @Test(arguments: [true, false]) func whatWasTakenAwayIsPutBackOrNamed(comesBack: Bool) async throws {
        let last = comesBack ? Self.list : Self.anew + "\nlet plants = 1"
        let run = try await ScriptedRun(first: Self.list, steps: 1, written: ["First.swift": [edit(Self.list, Self.anew), edit(Self.anew, last)]], checked: ["OK"],
                                        iPhone: true, instruction: "植物の一覧をいい感じに直してください。")
        let asked = await run.model.instructions(for: "First.swift")
        #expect(asked.count == 2 && asked.last?.contains("前のコード:\n.onDelete(perform: remove)") == true)
        #expect(run.text("First.swift").contains(".onDelete") == comesBack)
        let end = try #require(run.reports.last)
        #expect(end.contains("前にあった「削除」が、アプリのどこからもできなくなっています") == !comesBack, "\(end)")
        #expect(end.contains("直りきらなかった所") == !comesBack)
    }
}

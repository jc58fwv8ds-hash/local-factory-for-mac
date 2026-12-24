import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-23: 「植物の水やりを管理するアプリ」 was reported as done, and its sheet had no 「追加」 button on the iPhone.
@Suite struct UnshownToolbarCheckTests {
    private func found(_ texts: String...) -> [UnshownToolbarCheck.Finding] {
        UnshownToolbarCheck.findings(in: texts.enumerated().map { ("File\($0.offset).swift", $0.element) })
    }

    /// The sheet of that app, shortened; `inside` wraps the form.
    private func addView(_ inside: (String) -> String = { $0 }) -> String {
        """
        struct AddPlantView: View {
            @Environment(\\.dismiss) private var dismiss
            @State private var name = ""
            var body: some View {
        """ + inside("""
                Form { TextField("名前", text: $name) }
                    .navigationTitle("植物を追加")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("追加") { save(); dismiss() }.disabled(name.isEmpty)
                        }
                    }
        """) + """
            }
        }
        """
    }

    private func list(opens: String, by presentation: String = ".sheet(isPresented: $isAdding)") -> String {
        """
        struct PlantListView: View {
            @State private var isAdding = false
            var body: some View {
                NavigationStack {
                    List {}
                        .toolbar { Button("追加", systemImage: "plus") { isAdding = true } }
                        \(presentation) {
                            \(opens)
                        }
                }
            }
        }
        """
    }

    @Test func theSheetOfThePlantAppIsFoundWhereItIsOpened() throws {
        let hidden = try #require(found(addView(), list(opens: "AddPlantView()")).first)
        #expect(hidden == .init(path: "File1.swift", line: 8, view: "AddPlantView", buttons: ["追加"]))
        #expect(hidden.message.contains("「追加」") && hidden.message.contains("NavigationStack { AddPlantView(…) }"))
        #expect(found(addView(), list(opens: "AddPlantView()")).count == 1)
    }

    @Test(arguments: [".sheet(item: $chosen)", ".fullScreenCover(isPresented: $isAdding)", ".popover(isPresented: $isAdding)",
                      ".sheet(isPresented: $isAdding, onDismiss: { reload() })"])
    func everyWayToOpenAScreenCounts(presentation: String) {
        #expect(found(addView(), list(opens: "AddPlantView()", by: presentation)).map(\.view) == ["AddPlantView"])
    }

    /// 2026-12-25 mutation audit: `NavigationSplitView` had no case of its own; dropping it from the stack list below
    /// passed every test here, since only `NavigationStack` and `NavigationView` were ever tried.
    @Test func wrappedOnEitherSideItIsShown() {
        #expect(found(addView(), list(opens: "NavigationStack { AddPlantView() }")).isEmpty)
        #expect(found(addView(), list(opens: "NavigationStack(path: $path) { AddPlantView() }")).isEmpty)
        #expect(found(addView(), list(opens: "NavigationView { AddPlantView() }")).isEmpty)
        #expect(found(addView(), list(opens: "NavigationSplitView { AddPlantView() }")).isEmpty)
        #expect(found(addView { "NavigationStack {\n\($0)\n}" }, list(opens: "AddPlantView()")).isEmpty)
    }

    /// The button may stand deeper: in a view inside the view that is opened, or in the closure itself.
    @Test func itIsFoundThroughOtherViewsAndWithoutOne() {
        let outer = "struct AddScreen: View { var body: some View { VStack { AddPlantView() } } }"
        #expect(found(addView(), outer, list(opens: "AddScreen()")).map(\.view) == ["AddScreen"])
        #expect(found(list(opens: "Form {}.toolbar { Button(\"保存\") {} }")).map(\.buttons) == [["保存"]])
        let wrapping = "struct AddScreen: View { var body: some View { NavigationStack { AddPlantView() } } }"
        #expect(found(addView(), wrapping, list(opens: "AddScreen()")).isEmpty)
    }

    @Test func aProjectsOwnContainerCounts() {
        let own = "struct Framed<Content: View>: View { let content: Content; var body: some View { NavigationStack { VStack { content } } } }"
        #expect(found(addView(), own, list(opens: "Framed { AddPlantView() }")).isEmpty)
        let helper = "extension View { func framed() -> some View { NavigationStack { self } } }"
        #expect(found(addView(), helper, list(opens: "AddPlantView().framed()")).isEmpty)
    }

    @Test func theFirstScreenOfTheAppNeedsOneToo() {
        let app = "@main struct PlantApp: App { var body: some Scene { WindowGroup { AddPlantView() } } }"
        #expect(found(addView(), app).map(\.path) == ["File1.swift"])
    }

    /// Pushed screens, the row above the keyboard, a bar without buttons, and words in comments and strings.
    @Test func whatIsShownOrHidesNothingIsLeftAlone() {
        let pushed = "struct Home: View { var body: some View { NavigationStack { NavigationLink(\"追加\") { AddPlantView() } } } }"
        #expect(found(addView(), pushed).isEmpty)
        let keyboard = "Form {}.toolbar { ToolbarItemGroup(placement: .keyboard) { Button(\"完了\") {} } }"
        #expect(found(list(opens: keyboard)).isEmpty)
        #expect(found(list(opens: "Form {}.toolbar(.hidden)")).isEmpty)
        #expect(found(list(opens: "Text(\".toolbar { Button(1) }\") // .toolbar { Button(\"x\") {} }")).isEmpty)
        #expect(found(addView(), "#Preview { AddPlantView() }").isEmpty)
    }

    /// A sheet of a sheet is a screen of its own: its button does not count for the one below.
    @Test func eachSheetIsJudgedByItself() {
        let nested = "Form {}.sheet(isPresented: $deeper) { NavigationStack { AddPlantView() } }"
        #expect(found(addView(), list(opens: nested)).isEmpty)
        let hidden = "NavigationStack { Form {}.sheet(isPresented: $deeper) { AddPlantView() } }"
        #expect(found(addView(), list(opens: hidden)).count == 1)
    }

    private func project(_ setting: String, _ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("unshown-toolbar-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        for (path, text) in files.merging(["App.xcodeproj/project.pbxproj": setting], uniquingKeysWith: { $1 }) {
            try text.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
        }
        return root
    }

    @Test func onlyIPhoneProjectsAreRead() throws {
        for (setting, expected) in [("IPHONEOS_DEPLOYMENT_TARGET = 18.0;", ["List.swift"]), ("MACOSX_DEPLOYMENT_TARGET = 15.0;", [])] {
            let root = try project(setting, ["Add.swift": addView(), "List.swift": list(opens: "AddPlantView()")])
            defer { try? FileManager.default.removeItem(at: root) }
            #expect(UnshownToolbarCheck.diagnostics(rootURL: root).map(\.relativePath) == expected)
        }
    }

    /// Two files with a hidden button: before, the second counted as repaired together with the first and was never touched.
    @Test @MainActor func everyFileGetsItsRepairAndWhatRemainsIsNamed() throws {
        let second = list(opens: "AddPlantView()").replacingOccurrences(of: "PlantListView", with: "PlantGridView")
        let root = try project("IPHONEOS_DEPLOYMENT_TARGET = 18.0;",
                               ["Add.swift": addView(), "Grid.swift": second, "List.swift": list(opens: "AddPlantView()")])
        defer { try? FileManager.default.removeItem(at: root) }
        let autopilot = FileChangeAutopilot()
        autopilot.rootPath = root.path
        var repaired: [String] = []
        while let next = autopilot.nextStaticRepair(root: root, savedFiles: []), repaired.count < 5 {
            repaired.append(next.relativePath)
            autopilot.repairedStaticChecks.formUnion(next.diagnostics.map(FileChangeAutopilot.key))
        }
        #expect(repaired == ["Grid.swift", "List.swift"])
        let report = ProjectValidationReport(startedAt: .now, finishedAt: .now, checks: [])
        #expect(autopilot.verdict(fixedLeftover: false, report: report).unusable.map { $0.prefix(10) } == ["Grid.swift", "List.swift"])
    }
}

import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// 2026-12-24: the same request gave a plan of four files twice, and once one of three: the list's own screen was left out, kept
/// its grey ground and its bold title, and the run ended with 「できました」.
@MainActor
final class MeasuredLookPlanTests {
    private static let rules = "\n\n" + DesignTaste.rulesMark + ":\n- 「使い方」 " + DesignTaste.noBold + "。画面のファイルを変える。\n" + DesignTaste.lookFileMark + "\nenum Look {}"
    private static let request = "このサイトの雰囲気を、このアプリに取り入れて。色と書体の規則だけ写して。" + rules
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarnessLookPlan-\(UUID())")

    init() throws {
        try write("App.xcodeproj/project.pbxproj", "IPHONEOS_DEPLOYMENT_TARGET = 18.0;")
        try write("App/ContentView.swift", screen("List {}.navigationTitle(\"本棚\")"))
        try write("App/Views/Row.swift", screen("Text(\"本\").bold()"))
        try write("App/Views/Done.swift", screen("Text(\"本\").font(Look.bodyText)"))
        try write("App/Theme.swift", "import SwiftUI\nstruct Card: ViewModifier { func body(content: Content) -> some View { content.font(.title).bold() } }")
        try write("Widget/Small.swift", screen("Text(\"本\").bold()"))
        try write("AppTests/ShelfTests.swift", screen("Text(\"本\").bold()"))
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func screen(_ body: String) -> String { "import SwiftUI\nstruct Shelf: View {\n    var body: some View {\n        \(body)\n    }\n}\n" }

    private func write(_ path: String, _ text: String) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func completed(_ paths: [String] = ["App/Views/Look.swift", "App/Views/Row.swift"], request: String = request) -> [ArtifactCreationTarget] {
        MeasuredLookCheck.completed(ArtifactCreationPlan(instruction: request, targets: paths.map { .init(relativePath: $0, instruction: "変える") }), rootURL: root).targets
    }

    @Test func aScreenThePlanLeavesOutIsAdded() throws {
        let targets = completed()
        #expect(targets.map(\.relativePath) == ["App/Views/Look.swift", "App/Views/Row.swift", "App/ContentView.swift"])
        #expect(targets[1].instruction == "変える")
        #expect(targets.last?.instruction == "この画面のファイルを「使い方」のとおりに変える。前の見た目が残っている所: .navigationTitle が付いている部品に .lookScreen() がない")
        #expect(completed(["App/Look.swift", "app/contentview.swift", "App/Views/Row.swift"]).count == 3)
    }

    /// 2026-12-25 mutation audit: `completed()` caps a left-out screen's instruction at 8 findings too (same `.prefix(8)`
    /// as `left()`); raising it to 80 still passed every existing test, since none put 9 violations in one left-out file.
    @Test func aLeftOutScreenNamesOnlyItsFirstEightRests() throws {
        let many = (1...9).map { "Text(\"\($0)\").bold()" }.joined(separator: "\n")
        try write("App/ContentView.swift", screen(many))
        let instruction = try #require(completed().last?.instruction)
        for number in 1...8 { #expect(instruction.contains("「Text(\"\(number)\").bold()」(太字を外す)"), "\(instruction)") }
        #expect(!instruction.contains("「Text(\"9\").bold()」(太字を外す)"), "\(instruction)")
    }

    @Test func anyOtherPlanStaysAsItIs() throws {
        #expect(completed(request: "この本棚を直して。").count == 2)
        #expect(completed(request: "一覧だけ、このサイトの雰囲気にして。" + Self.rules).count == 2)
        #expect(completed(["App/Views/Row.swift"]).count == 1)
        try FileManager.default.removeItem(at: root.appendingPathComponent("App.xcodeproj"))
        #expect(completed().count == 2)
    }

    /// What does not fit into the plan is found at the end, among the files the run did not save.
    @Test func aPlanHoldsEightFilesAndTheRestIsFoundAtTheEnd() throws {
        for number in 1...8 { try write("App/Views/Page\(number).swift", screen("Text(\"\(number)\").bold()")) }
        #expect(completed().count == ArtifactCreationPlan.maximumTargets)
        func found(_ saved: [String], request: String = Self.request) -> [String] {
            MeasuredLookCheck.diagnostics(request: request, rootURL: root, savedFiles: saved).map(\.relativePath).compactMap { $0 }
        }
        #expect(found(["App/Views/Look.swift", "App/Views/Row.swift"]) == ["App/ContentView.swift"] + (1...8).map { "App/Views/Page\($0).swift" } + ["App/Views/Row.swift"])
        // Before the look file is there, the other screens are not to be touched; nor when one part was asked for.
        #expect(found([]).isEmpty && found(["App/Views/Row.swift"]) == ["App/Views/Row.swift"])
        #expect(found(["App/Views/Look.swift", "App/Views/Row.swift"], request: "一覧だけ、この雰囲気に。" + Self.rules) == ["App/Views/Row.swift"])
    }

    @Test(arguments: [
        ("設定画面をこのサイトの雰囲気にして。", true), ("カレンダー画面に、この色を取り入れて。", true), ("一覧だけこの感じにして。", true),
        ("このサイトの雰囲気を、このアプリに取り入れて。色の規則だけ写して。", false), ("全画面をこの雰囲気に。", false), ("アプリの画面をこの雰囲気に。", false),
        ("アプリ画面を、この資料のように。", false), ("画面はこの資料のように。", false),
    ])
    func whatThePersonAsksForDecidesHowFarItGoes(_ words: String, _ isPart: Bool) {
        #expect(MeasuredLookCheck.isForOnePart(words + Self.rules + "\n一覧画面を変える。ボタンだけ。") == isPart)
    }

    @Test func thePlanTheRunStartsWithIsTheWholeOne() async throws {
        struct Planner: ModelInferenceProvider {
            func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
                AsyncThrowingStream {
                    $0.yield(#"{"files":[{"path":"App/Views/Look.swift","instruction":"作る"},{"path":"App/Views/Row.swift","instruction":"変える"}]}"#)
                    $0.finish()
                }
            }
        }
        let session = ArtifactPlanSession(rootPath: root.path, model: .init(identifier: "scripted", displayName: "台本", runtime: .backburner),
                                          editor: ProjectFileEditor(), inferenceProvider: Planner()) { _ in }
        session.instruction = Self.request
        session.generate(existingPaths: ["App/ContentView.swift", "App/Views/Row.swift"])
        for _ in 0..<500 where session.isGenerating { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.plan?.targets.map(\.relativePath) == ["App/Views/Look.swift", "App/Views/Row.swift", "App/ContentView.swift"], "\(session.errorMessage ?? "")")
    }
}

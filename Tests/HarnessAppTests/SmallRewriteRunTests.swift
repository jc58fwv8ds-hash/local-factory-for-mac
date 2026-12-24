import Foundation
import Testing
@testable import HarnessApp
@testable import HarnessCore

/// The run that writes the few lines of a vague request: no model is asked, and what does not hold is taken out again.
@MainActor
@Suite(.serialized)
struct SmallRewriteRunTests {
    private static let label = "Text(\"残り\")\n    .font(.caption)", larger = "Text(\"残り\")\n    .font(.callout)"

    private static func rewrite(_ path: String, _ before: String, _ after: String) -> SmallRewrite {
        SmallRewrite(path: path, before: before.components(separatedBy: "\n"), after: after.components(separatedBy: "\n"), changes: ["小さい文字を大きくする"])
    }
    private static let request = VagueRequest.instruction("いい感じに直して。", [rewrite("First.swift", label, larger),
                                                                              rewrite("Second.swift", "let second = 1", "let second = 2")])

    private func run(first: String = label, written: [String: [String]] = [:], failingFirst: Bool = false, iPhone: Bool = false, failingWith: String? = nil,
                     resuming: Bool = false, writtenBefore: [String] = [], instruction: String = request, breaking: String? = nil,
                     touching: (FileChangeAutopilot, Bool) -> Void = { _, _ in }) async throws -> ScriptedRun {
        try await ScriptedRun(first: first, written: written, checked: [], failingFirst: failingFirst, iPhone: iPhone, failingWith: failingWith, resuming: resuming,
                              writtenBefore: writtenBefore, instruction: instruction, breaking: breaking, touching: touching)
    }
    private func asked(_ run: ScriptedRun) async -> Int {
        var count = await run.model.questions.count + run.model.readings.count
        for name in ["First.swift", "Second.swift", "?"] { count += await run.model.instructions(for: name).count }
        return count
    }
    private func original(_ run: ScriptedRun, _ text: String = label) -> String { run.first.replacingOccurrences(of: Self.larger, with: text) }

    @Test func theLinesAreWrittenWithoutAModel() async throws {
        let run = try await run(iPhone: true)
        #expect(run.text("First.swift") == run.first.replacingOccurrences(of: Self.label, with: Self.larger) && run.text("Second.swift") == "let second = 2\n")
        #expect(await asked(run) == 0)   // neither to write nor to check a step, nor to read the finished app
        #expect(run.good == true && run.reports.last == "できました。ビルドとテストに合格しました(保存 2 件、修正 0 回)。" + FileChangeAutopilot.othersAreAsked)
    }

    @Test func theyAreTakenOutWhenTheBuildNoLongerPasses() async throws {
        let run = try await run(breaking: "let second = 2")
        #expect(run.text("First.swift") == run.first && run.text("Second.swift") == "let second = 1\n")
        #expect(await asked(run) == 0)
        #expect(run.good == false && run.closed == false)
        #expect(run.reports.last == "小さな直しを入れてみましたが、ビルドかテストに通らなくなったので、元に戻しました(First.swift、Second.swift)。アプリは直す前のままです。"
                + FileChangeAutopilot.othersAreAsked)
    }

    /// What somebody wrote there meanwhile is not thrown away.
    @Test func aFileChangedMeanwhileIsNamedInstead() async throws {
        let run = try await run(breaking: "let second = 2", touching: { autopilot, hasBegun in
            guard !hasBegun, let report = autopilot.onReport else { return }
            autopilot.onReport = { [unowned autopilot] text in
                report(text)
                guard text.hasPrefix("First.swift を") else { return }
                try? Data("let mine = 1\n".utf8).write(to: URL(fileURLWithPath: autopilot.rootPath + "/First.swift"))
            }
        })
        #expect(run.text("First.swift") == "let mine = 1\n" && run.text("Second.swift") == "let second = 1\n")
        #expect(run.good == false && run.reports.last == "小さな直しを入れてみましたが、ビルドかテストに通らなくなったので元に戻そうとしましたが、First.swift は中が変わっていて戻せませんでした。"
                + FileChangeAutopilot.othersAreAsked)
    }

    /// Stopped after the first file: the second follows, and both go when it does not hold.
    @Test func aRunStoppedInTheMiddleGoesOnWithItsLines() async throws {
        let good = try await run(first: Self.larger, resuming: true)
        #expect(good.text("First.swift") == good.first && good.text("Second.swift") == "let second = 2\n")
        #expect(await asked(good) == 0)
        #expect(good.good == true && good.reports.last?.hasSuffix(FileChangeAutopilot.othersAreAsked) == true)
        let bad = try await run(first: Self.larger, resuming: true, breaking: "let second = 2")
        #expect(bad.text("First.swift") == original(bad) && bad.text("Second.swift") == "let second = 1\n" && bad.good == false)
    }

    /// Stopped while the build was checking what had been written: the check comes first, and it is still these lines that are taken out.
    @Test func linesWrittenBeforeAStopAreTakenOutAsWell() async throws {
        let run = try await run(first: Self.larger, writtenBefore: ["First.swift"], breaking: "let second = 1")
        #expect(run.text("First.swift") == original(run) && run.text("Second.swift") == "let second = 1\n")
        #expect(await asked(run) == 0)
        #expect(run.good == false && run.reports.last?.contains("元に戻しました(First.swift)。") == true)
    }

    /// Stopped between saving and noting it: written, but the plan does not know.
    @Test func linesThatStandThereAlreadyAreLeft() async throws {
        let run = try await run(first: Self.larger)
        #expect(run.text("First.swift") == run.first && run.text("Second.swift") == "let second = 2\n")
        #expect(await asked(run) == 0)
        #expect(run.reports.contains("First.swift はすでに頼まれた形になっていたので、そのままにしました。") && run.good == true)
    }

    /// Other lines than those that were read: nothing is guessed.
    @Test func aFileThatNoLongerHasTheLinesEndsTheRun() async throws {
        let run = try await run(first: "Text(\"あと\")")
        #expect(run.text("First.swift") == run.first && run.text("Second.swift") == "let second = 1\n")
        #expect(await asked(run) == 0)
        #expect(run.good != true && run.reports.last?.contains("直す所を選んだあとに、コードが変わりました") == true)
    }

    /// The project did not pass before: that is repaired as before any request, and the lines come after it.
    @Test func whatWasBrokenBeforeIsRepairedAsEver() async throws {
        let fixed = "<<<<<<< いま\nlet one = zero\n=======\nlet one = 1\n>>>>>>> 変更後"
        let run = try await run(first: Self.label + "\nlet one = zero", written: ["First.swift": [fixed]], failingFirst: true)
        #expect(await run.model.instructions(for: "First.swift").count == 1)
        #expect(run.text("First.swift").contains("let one = 1") && run.text("First.swift").contains(Self.larger) && run.text("Second.swift") == "let second = 2\n")
        #expect(run.good == true)
    }

    /// A file not yet made does not take its lines from a plan meant for one that is already there
    /// (2026-12-24, mutation testing: ft not written yet).
    @Test func aNewFileIsNotWrittenAsASmallRewrite() throws {
        let folder = try CodeFolder(["First.swift": Self.label])
        let session = FileChangeSession(rootPath: folder.root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
                                        editor: ProjectFileEditor(), gitCheckpointProvider: NoCheckpoints(), inferenceProvider: ScriptedWriter(written: [:], checked: []),
                                        validationProvider: Passing(after: 0, whileFirstIsThere: false, breaking: nil, output: nil), onGenerationEvent: { _ in })
        session.document = EditableSourceDocument(relativePath: "First.swift", content: Self.label)
        session.isCreatingNewFile = true
        session.artifactPlan = ArtifactCreationPlan(instruction: Self.request, targets: [ArtifactCreationTarget(relativePath: "First.swift", instruction: "小さい文字を大きくする")])
        #expect(session.writesSmallRewrites() == false)
    }

    /// Two copies of one work are merged by a plan of the model's, which a run of its own lines does not have.
    @Test func noCopiesOfTestsAreMergedHere() throws {
        let folder = try CodeFolder(["App/Translator.swift": "actor Translator {}", "App/Speaker.swift": "final class Speaker {}",
                                     "AppTests/TranslatorTests.swift": "@Test func one() { #expect(readNumber(\"3\") == \"さんぼん\") }",
                                     "AppTests/SpeakerTests.swift": "@Test func three() { #expect(s.read(\"3本\") == \"さんぼん\") }"])
        let session = FileChangeSession(rootPath: folder.root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
                                        editor: ProjectFileEditor(), gitCheckpointProvider: NoCheckpoints(), inferenceProvider: ScriptedWriter(written: [:], checked: []),
                                        validationProvider: Passing(after: 0, whileFirstIsThere: false, breaking: nil, output: nil), onGenerationEvent: { _ in }), autopilot = session.autopilot, root = folder.root.path
        autopilot.rootPath = root
        defer { FileChangeAutopilot.keepTestsRequested("片付け", root: root) }
        let failing = BuildFailureDiagnostic(validationKind: .xcodeTest, relativePath: "App/Translator.swift", line: nil, column: nil,
                                             message: "テスト one が失敗(TranslatorTests.swift): Expectation failed")
        let plan = BuildRepairPlan(targets: [BuildRepairTarget(relativePath: "App/Translator.swift", diagnostics: [failing])], unresolvedErrorCount: 0)
        FileChangeAutopilot.keepTestsRequested(Self.request, root: root)
        #expect(autopilot.consolidationRequest(session, plan: plan) == nil)
        FileChangeAutopilot.keepTestsRequested("植物を名前で検索できるようにして", root: root)
        #expect(autopilot.consolidationRequest(session, plan: plan) != nil)
    }

    /// Its words are Factory's own question: 「遅れたとき」 in it is no report of a trouble, so the finished app is read as for any request.
    @Test func anAnswerIsReadAgainstTheFinishedApp() async throws {
        let asked = VagueRequest.Question(question: "水やりが遅れて期限を過ぎた植物はどう見せますか？", options: ["赤い文字", "一番上に出す"])
        let answer = try #require(VagueRequestAnswer("1はB", questions: [asked])?.request)
        #expect(CodeChatIntent.mentionsNotWorking(answer))
        let edit = "<<<<<<< いま\nlet second = 1\n=======\nlet second = 2\n>>>>>>> 変更後"
        let run = try await ScriptedRun(written: ["First.swift": ["変更なし"], "Second.swift": [edit]], checked: ["OK", "OK"], iPhone: true, instruction: answer)
        #expect(await run.model.readings.count == 1)
    }

    /// What could be better in the app is told, not repaired: nobody asked for it here.
    @Test func whatTheCodeShowsIsOnlyTold() async throws {
        let twice = "\nlet names = [\n    \"a\": 1,\n    \"a\": 2\n]"
        let ordinary = try await run(first: Self.label + twice, iPhone: true, instruction: "二つ直して")
        #expect(await asked(ordinary) > 0)
        let run = try await run(first: Self.label + twice, iPhone: true)
        #expect(await asked(run) == 0)
        #expect(run.text("First.swift").contains(Self.larger) && run.reports.last?.contains("直りきらなかった所: First.swift") == true)
    }

    /// Nothing says that the lines are wrong when the Mac could not check them.
    @Test func aCheckThatCouldNotRunTakesNothingBack() async throws {
        let run = try await run(failingWith: "xcodebuild: error: Unable to find a destination matching the provided destination specifier", breaking: "let second = 2")
        #expect(run.text("First.swift").contains(Self.larger) && run.text("Second.swift") == "let second = 2\n")
        #expect(run.reports.last?.contains("未検証") == true)
    }

    /// 「続けて」 and other short words leave the request before them, but not its lines.
    @Test func theNextRequestDoesNotInheritTheLines() {
        let root = "/tmp/small-rewrites-\(UUID())", key = "harness.autopilot.request." + root
        defer { UserDefaults.standard.removeObject(forKey: key) }
        FileChangeAutopilot.keepTestsRequested(Self.request, root: root)
        #expect(!VagueRequest.rewrites(in: FileChangeAutopilot.currentRequest(root: root)).isEmpty)
        FileChangeAutopilot.keepTestsRequested("文字を青に", root: root)
        #expect(FileChangeAutopilot.currentRequest(root: root) == nil)
        FileChangeAutopilot.keepTestsRequested("植物を名前で検索できるようにして", root: root)
        FileChangeAutopilot.keepTestsRequested("続けて", root: root)
        #expect(FileChangeAutopilot.currentRequest(root: root) == "植物を名前で検索できるようにして")
    }

    /// The plan comes from the lines, a moment later so that the screen sees it begin and end.
    @Test func thePlanIsMadeWithoutAModel() async throws {
        let folder = try CodeFolder(["First.swift": Self.label, "Second.swift": "let second = 1\n"]), model = ScriptedWriter(written: [:], checked: [])
        func planned(_ instruction: String) async throws -> ArtifactPlanSession {
            let session = ArtifactPlanSession(rootPath: folder.root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
                                              editor: ProjectFileEditor(), inferenceProvider: model, onGenerationEvent: { _ in })
            session.instruction = instruction
            session.generate(existingPaths: ["First.swift", "Second.swift"])
            #expect(session.isGenerating)
            for _ in 0..<500 where session.isGenerating { try await Task.sleep(for: .milliseconds(10)) }
            return session
        }
        let session = try await planned(Self.request)
        #expect(session.plan?.targets.map(\.relativePath) == ["First.swift", "Second.swift"] && session.errorMessage == nil)
        try Data("let second = 5\n".utf8).write(to: folder.root.appendingPathComponent("Second.swift"))
        let changed = try await planned(Self.request)
        #expect(changed.plan == nil && changed.errorMessage?.contains("コードが変わりました") == true)
        #expect(await model.instructions(for: "?").isEmpty)
    }
}

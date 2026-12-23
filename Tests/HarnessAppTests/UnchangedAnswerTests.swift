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
        let run = try await Run(written: ["First.swift": [Self.unchanged, Self.changed], "Second.swift": [Self.second]],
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
        let run = try await Run(written: ["First.swift": [Self.unchanged, Self.changed], "Second.swift": [Self.second]],
                                checked: ["MISSING: first がまだ 1 のままです。", "OK", "OK"])
        let asked = await run.model.instructions(for: "First.swift")
        #expect(asked.count == 2)
        #expect(asked.last?.contains("このファイルにまだ無いこと: first がまだ 1 のままです。") == true)
        #expect(asked.last.map { WriterRetry.marks.contains(where: $0.contains) } == true)   // with some freedom, not the same answer again
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
        #expect(run.reports.last?.hasPrefix("できました。") == true && run.reports.last?.contains("保存 2 件") == true)
    }

    @Test func aFileThatNeverChangesIsLeftOutAndNamed() async throws {
        let run = try await Run(written: ["First.swift": [Self.unchanged, Self.unchanged], "Second.swift": [Self.second]],
                                checked: ["MISSING: first がまだ 1 のままです。", "OK"])
        #expect(await run.model.instructions(for: "First.swift").count == 2)
        #expect(run.text("Second.swift") == "let second = 2\n")
        #expect(!run.reports.contains { $0.contains("すでに頼まれた形") })
        #expect(run.reports.last?.contains("First.swift") == true)   // the end says what was left out
    }

    @Test func nothingChangedAtAllIsNotToldAsDone() async throws {
        let run = try await Run(written: ["First.swift": [Self.unchanged, Self.unchanged], "Second.swift": [Self.unchanged]],
                                checked: ["MISSING: first がまだ 1 のままです。", "OK"])
        #expect(run.reports.last?.hasPrefix("First.swift に、頼まれたことの一部を入れられませんでした。") == true)
        #expect(run.good == false)
        #expect(await run.model.questions.count == 2)   // the second file is judged anew, whatever happened to the first
    }

    @Test func everyFileRightlyUnchangedIsToldAsAlreadyDone() async throws {
        let run = try await Run(written: ["First.swift": [Self.unchanged], "Second.swift": [Self.unchanged]], checked: ["OK", "OK"])
        #expect(run.reports.last == "頼まれたことは、すでにできていました(ビルドとテストは通っています)。")
        #expect(run.good == true)
    }

    /// The repair before the request had done it as well; the end names the file this run changed.
    @Test func whatTheRepairAlreadyDidIsNotToldAsThereBefore() async throws {
        let run = try await Run(written: ["First.swift": [Self.changed, Self.unchanged], "Second.swift": [Self.unchanged]],
                                checked: ["OK", "OK"], failingFirst: true)
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
        #expect(run.reports.contains("直して通るようになりました(修正 1 回)。頼まれたことに進みます。"))
        #expect(run.reports.last == "頼まれたことは、もう入っています。先に直した First.swift のほかに、変えたファイルはありません(ビルドとテストは通っています)。")
        #expect(run.good == true)
    }

    @Test func anAnswerOfTheCheckThatCannotBeReadIsNoPass() async throws {
        let run = try await Run(written: ["First.swift": [Self.unchanged, Self.changed], "Second.swift": [Self.second]],
                                checked: ["たぶん大丈夫です", "OK", "OK"])
        let asked = await run.model.instructions(for: "First.swift")
        #expect(asked.count == 2 && asked.last?.contains("変更がない、または形式が崩れていた") == true)
        #expect(run.text("First.swift").hasPrefix("let first = 2"))
    }

    /// A repair left unchanged is never 「already done」: the build still fails on that file.
    @Test func aRepairIsNotJudged() async throws {
        let run = try await Run(written: ["First.swift": [Self.unchanged, Self.changed]], checked: ["OK"], repairing: true)
        #expect(await run.model.instructions(for: "First.swift").count == 2)
        #expect(await run.model.questions.isEmpty)
    }

    /// The same after the plan's files, while the plan is still there.
    @Test func aRepairAfterThePlanIsNotJudged() async throws {
        let run = try await Run(written: ["First.swift": [Self.changed, Self.unchanged, Self.changedAgain], "Second.swift": [Self.second]],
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

/// One run from the first file to its end, with a model that answers from a script.
@MainActor
private final class Run {
    /// Its own text in every run: what was tried on a file is remembered by its text.
    let first = "let first = 1\n// \(UUID())\n"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarnessUnchanged-\(UUID())")
    let model: ScriptedWriter
    var reports: [String] = []
    var good: Bool?

    init(written: [String: [String]], checked: [String], repairing: Bool = false, failingFirst: Bool = false,
         failingAfter: Bool = false) async throws {
        model = ScriptedWriter(written: written, checked: checked)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(first.utf8).write(to: root.appendingPathComponent("First.swift"))
        try Data("let second = 1\n".utf8).write(to: root.appendingPathComponent("Second.swift"))
        let targets = [ArtifactCreationTarget(relativePath: "First.swift", instruction: "一つ目の段階"),
                       ArtifactCreationTarget(relativePath: "Second.swift", instruction: "二つ目の段階")]
        var generated: (() -> Void)?
        let session = FileChangeSession(
            rootPath: root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
            editor: ProjectFileEditor(), gitCheckpointProvider: NoCheckpoints(), inferenceProvider: model,
            validationProvider: Passing(after: failingFirst || failingAfter ? 1 : 0),
            onGenerationEvent: { event in if case .started = event { return }; generated?() })
        await session.loadFiles()
        let autopilot = session.autopilot
        autopilot.secondWriterModel = { nil }
        autopilot.onReport = { [unowned self] in reports.append($0) }
        autopilot.onEnded = { [unowned self] good, _ in self.good = good }
        // What the screen does when a file is written, saved and checked.
        generated = { Task { autopilot.generationFinished(session) { Task {
            _ = await session.applyProposal()
            autopilot.applied(session)
            if !session.canContinueArtifactPlan { session.validation.start(onComplete: { _ in Task { await autopilot.validationFinished(session) } }) }
        } } } }
        let plan = ArtifactCreationPlan(instruction: "二つ直して", targets: targets)
        if repairing {
            await session.select("First.swift")
            session.aiInstruction = BuildRepairTarget.instructionOpening + "First.swift: error"
            autopilot.start(session)
        } else if failingFirst {
            autopilot.checkFirst(session, onComplete: { _ in }) { Task { await session.startArtifactPlan(plan); autopilot.start(session) } }
        } else {
            await session.startArtifactPlan(plan)
            autopilot.start(session)
        }
        for _ in 0..<600 where good == nil {
            try await Task.sleep(for: .milliseconds(10))
            // A run that only skipped files at its end starts the check itself.
            if !session.validation.isRunning, session.validation.report != nil, autopilot.isOn { await autopilot.validationFinished(session) }
        }
        #expect(good != nil, "the run did not end")
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func text(_ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }
}

private actor ScriptedWriter: ModelInferenceProvider {
    private var written: [String: [String]]
    private var checked: [String]
    private(set) var questions: [String] = []
    private var asked: [(path: String, text: String)] = []

    init(written: [String: [String]], checked: [String]) { (self.written, self.checked) = (written, checked) }

    func instructions(for path: String) -> [String] { asked.filter { $0.path == path }.map(\.text) }

    func events(for request: InferenceRequest) -> AsyncThrowingStream<String, Error> {
        let text = request.messages.last { $0.role == .user }?.content ?? ""
        let answer: String
        if text.hasPrefix("あるファイル") {
            questions.append(text)
            answer = checked.isEmpty ? "" : checked.removeFirst()
        } else {
            let path = ["First.swift", "Second.swift"].first { text.hasPrefix("対象ファイル: \($0)") } ?? "?"
            asked.append((path, text))
            answer = written[path]?.isEmpty == false ? written[path]!.removeFirst() : ""
        }
        return AsyncThrowingStream { $0.yield(answer); $0.finish() }
    }
}

private actor Passing: ProjectValidating {
    private var failures: Int
    init(after failures: Int) { self.failures = failures }
    func support(rootPath: String) async -> ProjectValidationSupport? { .init(system: .swiftPackage) }
    func validate(rootPath: String) async throws -> ProjectValidationReport {
        let passed = failures == 0
        failures = max(0, failures - 1)
        return .init(startedAt: .now, finishedAt: .now, checks: [ProjectValidationCheck(
            kind: .build, succeeded: passed, exitCode: passed ? 0 : 1,
            output: passed ? "ok" : rootPath + "/First.swift:1:5: error: cannot find 'one' in scope", outputWasTruncated: false, duration: 0)])
    }
}

private actor NoCheckpoints: GitCheckpointing {
    func create(rootPath: String, proposal: FileChangeProposal) -> GitFileCheckpoint? { nil }
    func restore(_ checkpoint: GitFileCheckpoint) throws -> FileChangeProposal { throw CancellationError() }
    func discard(_ checkpoint: GitFileCheckpoint) {}
}

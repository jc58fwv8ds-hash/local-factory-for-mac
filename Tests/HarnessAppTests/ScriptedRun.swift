import Foundation
import HarnessCore
import Testing
@testable import HarnessApp

/// One run from the first file to its end, with a model that answers from a script.
@MainActor
final class ScriptedRun {
    let first: String
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("HarnessScripted-\(UUID())")
    let model: ScriptedWriter
    var reports: [String] = []
    var good: Bool?
    /// Ended with something left that 「続けて」 goes on with.
    var closed: Bool?
    private var lastCheck: Date?

    /// `iPhone`: the folder has the project of an iPhone app, so that what only an iPhone shows is looked for.
    /// `steps`: how many of the two files the plan names. `failures`: how many checks fail, each at First.swift.
    /// `creating`: First.swift is not there before the run, and the checks fail for as long as it is there.
    /// `resuming`: the run was stopped once First.swift was written. `writtenBefore`: only its check was left.
    /// `failingWith`: what a failing check prints. `project`: the text of the project file. `lost`: the requests to the model, counted
    /// from 1, that end with an error instead of an answer.
    init(first: String = "let first = 1", steps: Int = 2, written: [String: [String]], checked: [String], repairing: Bool = false,
         failingFirst: Bool = false, failingAfter: Bool = false, iPhone: Bool = false, failures: Int = 0, creating: Bool = false,
         failingWith: String? = nil, project: String? = nil, lost: [Int: any Error] = [:], resuming: Bool = false, writtenBefore: [String] = [],
         instruction: String = "二つ直して") async throws {
        // Its own text in every run: what was tried on a file is remembered by its text.
        self.first = first + "\n// \(UUID())\n"
        model = ScriptedWriter(written: written, checked: checked, lost: lost)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("App.xcodeproj"), withIntermediateDirectories: true)
        if iPhone || project != nil {
            try Data((project ?? "IPHONEOS_DEPLOYMENT_TARGET = 18.0; /* First.swift */ /* Second.swift */").utf8).write(to: root.appendingPathComponent("App.xcodeproj/project.pbxproj"))
        }
        if !creating { try Data(self.first.utf8).write(to: root.appendingPathComponent("First.swift")) }
        try Data("let second = 1\n".utf8).write(to: root.appendingPathComponent("Second.swift"))
        let targets = [ArtifactCreationTarget(relativePath: "First.swift", instruction: "一つ目の段階"),
                       ArtifactCreationTarget(relativePath: "Second.swift", instruction: "二つ目の段階")]
        var plan = ArtifactCreationPlan(instruction: instruction, targets: Array(targets.prefix(steps)))
        if resuming { plan.markCompleted(relativePath: "First.swift") }
        var generated: (() -> Void)?
        let session = FileChangeSession(
            rootPath: root.path, model: ModelSelection(identifier: "scripted", displayName: "台本", runtime: .backburner),
            editor: ProjectFileEditor(), gitCheckpointProvider: NoCheckpoints(), inferenceProvider: model,
            validationProvider: Passing(after: failingFirst || failingAfter ? 1 : failures, whileFirstIsThere: creating, output: failingWith),
            artifactPlan: resuming ? plan : nil,
            onGenerationEvent: { event in if case .started = event { return }; generated?() })
        await session.loadFiles()
        let autopilot = session.autopilot
        autopilot.secondWriterModel = { nil }
        autopilot.onReport = { [unowned self] in reports.append($0) }
        autopilot.onEnded = { [unowned self] good, closed in (self.good, self.closed) = (good, closed) }
        // What the screen does when a file is written, saved and checked.
        generated = { Task { autopilot.generationFinished(session) { Task {
            _ = await session.applyProposal()
            autopilot.applied(session)
            if !session.canContinueArtifactPlan { session.validation.start(onComplete: { [unowned self] _ in Task { await self.tellCheck(session) } }) }
        } } } }
        FileChangeAutopilot.keepTestsRequested(instruction, root: root.path)
        if resuming {
            autopilot.resume(session, request: instruction)
        } else if !writtenBefore.isEmpty {
            FileChangeAutopilot.setPendingRepair(true, root: root.path)
            autopilot.checkFirst(session, written: writtenBefore, onComplete: { _ in }) {}
        } else if repairing {
            await session.select("First.swift")
            session.aiInstruction = BuildRepairTarget.instructionOpening + "First.swift: error"
            autopilot.start(session)
        } else if failingFirst {
            autopilot.checkFirst(session, onComplete: { _ in }) { Task { await session.startArtifactPlan(plan); autopilot.start(session) } }
        } else {
            await session.startArtifactPlan(plan)
            autopilot.start(session)
        }
        for _ in 0..<(failures > 1 || creating ? 3_000 : 600) where good == nil {
            try await Task.sleep(for: .milliseconds(10))
            // A run that only skipped files at its end starts the check itself.
            if !session.validation.isRunning, autopilot.isOn { await tellCheck(session) }
        }
        #expect(good != nil, "the run did not end")
    }

    /// Each check is told once, as the screen does: told twice, a repair on its way looked like one that had not helped.
    private func tellCheck(_ session: FileChangeSession) async {
        guard let report = session.validation.report, report.finishedAt != lastCheck else { return }
        lastCheck = report.finishedAt
        await session.autopilot.validationFinished(session)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removeObject(forKey: "harness.autopilot.request." + root.path)
    }

    func text(_ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }
}

actor ScriptedWriter: ModelInferenceProvider {
    private var written: [String: [String]]
    private var checked: [String]
    private(set) var questions: [String] = []
    private var asked: [(path: String, text: String)] = []

    private let lost: [Int: any Error]
    private var requests = 0

    init(written: [String: [String]], checked: [String], lost: [Int: any Error] = [:]) { (self.written, self.checked, self.lost) = (written, checked, lost) }

    func instructions(for path: String) -> [String] { asked.filter { $0.path == path }.map(\.text) }

    func events(for request: InferenceRequest) -> AsyncThrowingStream<String, Error> {
        let text = request.messages.last { $0.role == .user }?.content ?? ""
        let answer: String
        requests += 1
        if let error = lost[requests] { return AsyncThrowingStream { $0.finish(throwing: error) } }
        if text.hasPrefix("あるファイル") {
            questions.append(text)
            answer = checked.isEmpty ? "" : checked.removeFirst()
        } else {
            let path = ["First.swift", "Second.swift"].first { text.hasPrefix("対象ファイル: \($0)") || text.hasPrefix("新規ファイル: \($0)") } ?? "?"
            asked.append((path, text))
            answer = written[path]?.isEmpty == false ? written[path]!.removeFirst() : ""
        }
        return AsyncThrowingStream { $0.yield(answer); $0.finish() }
    }
}

private actor Passing: ProjectValidating {
    private var failures: Int
    private let whileFirstIsThere: Bool
    private let output: String?
    init(after failures: Int, whileFirstIsThere: Bool, output: String?) { (self.failures, self.whileFirstIsThere, self.output) = (failures, whileFirstIsThere, output) }
    func support(rootPath: String) async -> ProjectValidationSupport? { .init(system: .swiftPackage) }
    func validate(rootPath: String) async throws -> ProjectValidationReport {
        let passed = whileFirstIsThere ? !FileManager.default.fileExists(atPath: rootPath + "/First.swift") : failures == 0
        failures = max(0, failures - 1)
        return .init(startedAt: .now, finishedAt: .now, checks: [ProjectValidationCheck(
            kind: .build, succeeded: passed, exitCode: passed ? 0 : 1,
            output: passed ? "ok" : output ?? rootPath + "/First.swift:1:5: error: cannot find 'one' in scope", outputWasTruncated: false, duration: 0)])
    }
}

private actor NoCheckpoints: GitCheckpointing {
    func create(rootPath: String, proposal: FileChangeProposal) -> GitFileCheckpoint? { nil }
    func restore(_ checkpoint: GitFileCheckpoint) throws -> FileChangeProposal { throw CancellationError() }
    func discard(_ checkpoint: GitFileCheckpoint) {}
}

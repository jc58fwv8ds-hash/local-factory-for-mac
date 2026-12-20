import Foundation
import HarnessExecution

/// Reverification-value experiment (chappy review 2026-12-20 07:32 (d)1): a straight comparison
/// of two full `--suite-task` runs (reverification on vs off) cannot isolate reverification's own
/// marginal value, because each run calls the examiner's test GENERATION step independently, and
/// the generator's own randomness -- not reverification -- can account for any difference between
/// the two outcomes. This freezes ONE `BatchExaminerStage.GeneratedTests` (one live generation
/// call) and replays `BatchExaminerStage.confirmFindings` on that SAME frozen value twice, with
/// reverification off and on, so any difference between the two branches is reverification's own
/// effect on byte-identical input.
///
/// Also serves as the live remeasure of the `maskingOnlyThisExpectation` fix (chappy (e)2,
/// 2026-12-20): this loads the real s-171 suite task (`eval/realistic15-20261219/tasks/s-171.json`)
/// with its REFERENCE (correct) implementation standing in for "the code after the change" --
/// the same shape (JustifyKit, multi-`#expect` functions likely) that produced the masking bug's
/// false positive before the fix.
///
/// Ground truth for every examiner-written `#expect(a == b)` literal is free here, not designed
/// by hand: because `root` is the task's own REFERENCE (known-correct) implementation, any
/// literal whose expression fails when run against `root` is wrong BY CONSTRUCTION (the code
/// cannot be at fault), and any literal that does not fail is correct by the same construction.
/// This measures reverification only in the "code is actually correct" regime -- precisely the
/// regime where a wrong examiner expectation becomes a false success if left unreverified, but
/// NOT the regime of "does reverification cost real bugs" (that needs a deliberately buggy root,
/// left for a future run; not claimed here).
public enum ReverificationValueScenario {
    public static func run(candidate: URL, model: String, outputRoot: URL, taskPath: URL) async throws -> [String: Any] {
        struct SuiteTask: Decodable {
            let id: String; let objective: String; let initialFiles: [String: String]
            let protectedTests: [String]; let reference: [String: String]
        }
        let task = try JSONDecoder().decode(SuiteTask.self, from: Data(contentsOf: taskPath))
        let stamp = Int(Date().timeIntervalSince1970)
        let root = candidate.appendingPathComponent("work/reverification-value-\(stamp)")
        let directory = outputRoot.appendingPathComponent("reverification-value-\(stamp)")
        defer { try? FileManager.default.removeItem(at: root) }

        var files = task.reference // the code AFTER a correct change -- ground truth for every examiner test
        files["Package.swift"] = task.initialFiles["Package.swift"]
        for path in task.protectedTests { files[path] = task.initialFiles[path] } // visible tests never change
        for (path, content) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        let originals = task.initialFiles.filter { $0.key.hasPrefix("Sources/") } // the code BEFORE the change
        let permitted = Array(task.reference.keys)
        var visibleTests: [String: String] = [:]
        for path in task.protectedTests { visibleTests[path] = task.initialFiles[path] }

        let generateDirectory = directory.appendingPathComponent("generate")
        try FileManager.default.createDirectory(at: generateDirectory, withIntermediateDirectories: true)
        let generateRecord = BatchRunRecord(url: generateDirectory.appendingPathComponent("record.json"), start: Date(), values: [:])
        let generateStart = InferenceEnvironment.continuousSeconds()
        var result: [String: Any] = ["taskID": task.id, "model": model]
        guard let generated = try await BatchExaminerStage.generateExaminerTests(
            candidate: candidate, root: root.resolvingSymlinksInPath(), directory: generateDirectory, model: model,
            objective: task.objective, originals: originals, visibleTests: visibleTests, permitted: permitted,
            record: generateRecord, examineStart: generateStart) else {
            result["outcome"] = "noExaminerTestsGenerated"
            try write(result, to: directory)
            return result
        }

        // Ground truth: every `#expect(a == b)` literal the examiner wrote, graded against the
        // reference implementation's own test run (`generated.output`) -- free, not hand-designed.
        let literals = BatchExaminerStage.expectationLiterals(in: generated.tests)
        var literalRecords: [[String: Any]] = [], groundTruthWrongTests: Set<String> = []
        for (name, items) in literals {
            let failures = BatchExaminerStage.expectationFailures(of: name, in: generated.output)
            for item in items {
                let failure = failures.first { BatchExaminerStage.normalized($0.expression) == BatchExaminerStage.normalized(item.expression)
                    && BatchExaminerStage.normalized($0.expected) == BatchExaminerStage.normalized(item.written) }
                let wrong = failure != nil
                if wrong { groundTruthWrongTests.insert(name) }
                literalRecords.append(["test": name, "expression": item.expression, "written": item.written,
                                       "groundTruthWrong": wrong, "actualCorrectValue": failure?.actual ?? ""])
            }
        }
        result["literals"] = literalRecords
        result["groundTruthWrongTestCount"] = groundTruthWrongTests.count
        result["groundTruthCorrectTestCount"] = literals.count - groundTruthWrongTests.count
        result["generatedTestNames"] = literals.map(\.name)

        for branch in ["off", "on"] {
            let branchDirectory = directory.appendingPathComponent(branch)
            // BatchRunRecord.save() does not create its own parent directory -- in production
            // the caller always creates `dir` before any examiner call. Found live (2026-12-20):
            // without this, the OFF branch (which, unlike ON, triggers no other write that would
            // create the directory as a side effect) threw a file-not-found error from inside its
            // very last `note()` call, after the in-memory outcome was already correct but before
            // confirmFindings could return its Finding.
            try FileManager.default.createDirectory(at: branchDirectory, withIntermediateDirectories: true)
            let branchRecord = BatchRunRecord(url: branchDirectory.appendingPathComponent("record.json"), start: Date(), values: [:])
            let branchStart = InferenceEnvironment.continuousSeconds()
            var branchResult: [String: Any] = [:]
            do {
                let finding = try await BatchExaminerStage.confirmFindings(generated, reverificationEnabled: branch == "on",
                    candidate: candidate, root: root.resolvingSymlinksInPath(), directory: branchDirectory, model: model,
                    objective: task.objective, visibleTests: visibleTests, record: branchRecord, examineStart: branchStart)
                branchResult["confirmed"] = finding?.confirmed ?? []
                branchResult["hasFinding"] = finding != nil
            } catch { branchResult["runError"] = String(describing: error) }
            if let check = branchRecord["examinerCheck"] as? [String: Any] { branchResult["examinerCheck"] = check }
            result[branch] = branchResult
        }
        try write(result, to: directory)
        return result
    }

    private static func write(_ result: [String: Any], to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("outcome.json"), options: .atomic)
    }
}

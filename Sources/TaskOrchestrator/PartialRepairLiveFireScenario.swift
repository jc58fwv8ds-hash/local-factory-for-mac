import Foundation
import HarnessExecution

/// Partial repair adoption live-fire (chappy review 2026-12-20 07:32 (c)/(d)3): the natural
/// pipeline needs the examiner to independently discover two unrelated real defects across two
/// files in one pass before BatchExaminerStage.repair() ever sees them -- non-deterministic, and
/// no prior session observed it fire. This bypasses examiner discovery entirely: hand-builds a
/// Finding with one genuinely fixable bug (Alpha, wrong arithmetic) and one bug that NO possible
/// fix can resolve (Beta: the examiner's own written expectation is simply wrong, by
/// construction, independent of what the model writes -- the same shape as the real s-171
/// defect, deliberately reproduced here instead of left to chance), each isolated to its own
/// file, then calls repair() directly with real model calls for the repair rounds only. This
/// isolates the mechanism exactly the way chappy's (d) asked generation/verification/repair be
/// separated for measurement.
///
/// A public entry point in THIS module (not a `@testable import` from a test target) because
/// repair() needs a live IsolatedPackageExecution, which throws EXECUTION_ISOLATION_UNAVAILABLE
/// when invoked from inside `swift test`'s own process (found live 2026-12-20: the same call
/// that works from the HarnessKernelPilot CLI binary fails in 15 seconds flat under the test
/// runner's process, before any model call could plausibly have run that fast) -- every other
/// stage that touches IsolatedPackageExecution in this project (SuiteTaskRunner, SuiteCommand)
/// is likewise only ever invoked from the CLI binary, never from a Swift Testing target.
public enum PartialRepairLiveFireScenario {
    public static func run(candidate: URL, model: String, outputRoot: URL) async throws -> [String: Any] {
        let stamp = Int(Date().timeIntervalSince1970)
        let root = candidate.appendingPathComponent("work/partial-repair-livefire-\(stamp)")
        let directory = outputRoot.appendingPathComponent("partial-repair-livefire-\(stamp)")
        defer { try? FileManager.default.removeItem(at: root) }

        let packageSwift = """
        // swift-tools-version:5.9
        import PackageDescription
        let package = Package(name: "PartialKit", targets: [
            .target(name: "PartialKit"),
            .testTarget(name: "PartialKitTests", dependencies: ["PartialKit"]),
        ])
        """
        let alphaBuggy = "import Foundation\npublic func alphaDouble(_ x: Int) -> Int { return x + 1 }\n"
        let betaStub = "import Foundation\npublic func betaMystery(_ x: Int) -> Int { return x }\n"
        let acceptance = "import Testing\n@testable import PartialKit\n\n@Test func acceptance_sanity() { #expect(1 == 1) }\n"
        let files = ["Package.swift": packageSwift, "Sources/PartialKit/Alpha.swift": alphaBuggy,
                     "Sources/PartialKit/Beta.swift": betaStub, "Tests/PartialKitTests/AcceptanceTests.swift": acceptance]
        for (path, content) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }

        // Beta's "bug" must be impossible for ANY function to resolve, not just difficult.
        // Found live 2026-12-20, twice: (1) a single #expect(betaMystery(5) == 999999) let the
        // model satisfy it by hardcoding `return 999999`; (2) two tests requiring 999999 AND
        // 111111 for the same call correctly forced a decline, but the decline was Beta's OWN
        // internal overlap (one resolved, one didn't, both naming Beta.swift), never actually
        // testing Alpha-vs-Beta independence; (3) `betaMystery(5) * 2 == 7` (impossible for Int)
        // was defeated by widening the return type to Double (3.5 * 2 == 7.0) -- nothing pinned
        // the signature. `observed == observed + 1` is impossible for ANY Equatable numeric
        // type by reflexivity alone, with exactly one confirmed test name on Beta.swift, so
        // Beta's own resolved/failing sets never self-overlap and only Alpha's independence
        // is left to test.
        let examinerTests = """
        import Testing
        @testable import PartialKit

        @Test func examiner_alphaDoubleCase() throws {
            let observed = try (alphaDouble(5))
            #expect(observed == 10)
        }
        @Test func examiner_betaMysteryCase() throws {
            let observed = try (betaMystery(5))
            #expect(observed == observed + 1)
        }
        """
        let visibleTests = ["Tests/PartialKitTests/AcceptanceTests.swift": acceptance]
        let entries = [
            ExaminerRepairDiagnosis.Entry(test: "examiner_alphaDoubleCase", kind: "equality",
                expression: "alphaDouble(5)", expected: "10", observed: "6"),
            ExaminerRepairDiagnosis.Entry(test: "examiner_betaMysteryCase", kind: "equality",
                expression: "betaMystery(5)", expected: "betaMystery(5) + 1", observed: "5"),
        ]
        let finding = BatchExaminerStage.Finding(
            feedback: "Two independent defects were found in separate files.\n"
                + "- Sources/PartialKit/Alpha.swift: alphaDouble(5) should be 10 (double the input), observed 6.\n"
                + "- Sources/PartialKit/Beta.swift: betaMystery(5) should equal betaMystery(5) + 1, observed 5.\n"
                + "Fix every confirmed test.",
            confirmed: ["examiner_alphaDoubleCase", "examiner_betaMysteryCase"],
            verdicts: ["examiner_alphaDoubleCase": "confirmed", "examiner_betaMysteryCase": "confirmed"],
            examples: [], tests: examinerTests, target: "PartialKitTests", visibleTests: visibleTests,
            candidate: candidate, entries: entries, invariantRules: [])

        let permitted = ["Sources/PartialKit/Alpha.swift", "Sources/PartialKit/Beta.swift"]
        let protected: Set<String> = ["Tests/PartialKitTests/AcceptanceTests.swift"]
        // `evidence` must be a dedicated subdirectory, never the same as `directory`: production
        // (TaskOrchestrator.swift) always passes a separate "isolation" folder, because
        // IsolatedExecutionRecovery.reconcile() scans every top-level .json file in `evidence`
        // assuming it is one of ITS OWN receipts -- a non-receipt .json written into the same
        // directory (e.g. examiner-repair-diff.json, a JSON ARRAY) fails the dictionary cast and
        // throws EXECUTION_ISOLATION_UNAVAILABLE, with no live process involved at all. Found
        // live 2026-12-20 the hard way: an earlier version of this scenario passed `directory`
        // for both and failed every round before any isolation check could mean anything.
        let isolation = directory.appendingPathComponent("isolation")
        let isolated = IsolatedPackageExecution(candidate: candidate, root: root.resolvingSymlinksInPath(),
            taskID: "partial-repair-livefire-\(stamp)", protectedPaths: Array(protected), stable: candidate)
        let editor = RecordedProjectFileEditor(directory: directory.appendingPathComponent("edits"))
        var budget = RequirementCoverage.Budget()
        let record = BatchRunRecord(url: directory.appendingPathComponent("record.json"), start: Date(), values: [:])

        var runError: String?
        do {
            _ = try await BatchExaminerStage.repair(finding, root: root.resolvingSymlinksInPath(), directory: directory,
                model: model, objective: "PartialKitを2ファイルで実装してください。Alpha.swift の alphaDouble は入力を2倍にして返します。"
                    + "Beta.swift の betaMystery は入力をそのまま返します。",
                permitted: permitted, protected: protected, maxEdits: 2, maxLines: 50, editor: editor,
                isolated: isolated, evidence: isolation, budget: &budget, record: record)
        } catch { runError = String(describing: error) }

        let check = record["examinerCheck"] as? [String: Any]
        let alphaFinal = (try? String(contentsOf: root.appendingPathComponent("Sources/PartialKit/Alpha.swift"), encoding: .utf8)) ?? ""
        let betaFinal = (try? String(contentsOf: root.appendingPathComponent("Sources/PartialKit/Beta.swift"), encoding: .utf8)) ?? ""
        var result: [String: Any] = ["outcome": check?["outcome"] as? String ?? "MISSING",
            "alphaFinal": alphaFinal, "betaFinal": betaFinal, "examinerCheck": check ?? [:] as [String: Any]]
        if let runError { result["runError"] = runError }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("outcome.json"), options: .atomic)
        return result
    }
}

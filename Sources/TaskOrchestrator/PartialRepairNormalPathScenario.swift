import Foundation
import HarnessExecution

/// Partial repair adoption, normal-path integration (chappy review 2026-12-20 07:32 (c)/(d)3,
/// adopted 2026-12-20 14:06): PartialRepairLiveFireScenario calls `repair()` directly with a
/// hand-built `Finding` -- `confirmed`, `verdicts` and `entries` are all fabricated by this
/// module, so none of the day's actual confirmation pipeline (reverse-verification, crash
/// isolation, the blind recompute, today's invariant independent-check) is exercised before
/// `repair()` ever sees the Finding. Getting the EXAMINER'S OWN TEST GENERATION to independently
/// discover two unrelated bugs in one pass is non-deterministic and was explicitly left unsolved
/// there ("no prior session observed it fire").
///
/// This scenario moves the boundary one real stage earlier instead of leaving it at `repair()`:
/// the two-bug package and the examiner's test SOURCE are still fixed (reproducibility), but the
/// `Finding` handed to `repair()` now comes from a REAL, live call to
/// `BatchExaminerStage.confirmFindings` -- the same function `examine()` calls in every
/// production run -- instead of being typed in by hand. That call does its own live model calls
/// for reverse-verification and blind recomputation and makes its own decision about what counts
/// as confirmed; this scenario does not assume the outcome, it reports whatever `confirmFindings`
/// actually decided before going on to `repair()` with it. Only `generateExaminerTests`'s own
/// test-authoring call stays out of scope, for the same reproducibility reason as before.
///
/// Alpha/Gamma, not Alpha/Beta (chappy review 2026-12-20 second pass, (b)): the original
/// Alpha/Beta shape reused PartialRepairLiveFireScenario's self-referential
/// `#expect(observed == observed + 1)` for the second bug so repair() would decline it the same
/// way every time -- but that expectation is caught by `reverifyExpectations` BEFORE `repair()`
/// is ever reached (no independent derivation can agree with an unsatisfiable literal), so the
/// Finding handed to `repair()` always had only one confirmed test. That proved the
/// confirmFindings-to-repair() wire works; it never exercised repair()'s own partial-adoption
/// branch (BatchExaminerStage+Repair.swift's `resolvedTests`/`lastStillFailing` disjoint-files
/// check), which needs MORE than one confirmed test reaching repair() in the first place. Gamma
/// is a second, independently-derivable, non-self-referential bug in its own file, inside the
/// same `permitted` edit scope as Alpha so a still-failing Gamma registers as a relevant file at
/// all (`filesLikelyRelevant`'s `candidateFiles` is built only from `files`, i.e. permitted
/// production sources -- a defect in a file excluded from `permitted` would never show up as
/// "still failing in file X" and the disjoint-files gate could never fire for it). A first Gamma
/// shape (rounding vs. truncating division) was fixed correctly by the live builder in round 1
/// right alongside Alpha -- real progress (two real findings now flow all the way to a correct
/// multi-file repair), but not a partial split. The current Gamma (multi-key sort with a
/// tie-break rule the buggy stub ignores) is a second attempt at the same measurement. Whether
/// the live builder resolves Alpha but not Gamma within 3 rounds is itself what this scenario
/// measures, not assumed; if this attempt also fully resolves both, that is reported as-is, same
/// as the first.
public enum PartialRepairNormalPathScenario {
    public static func run(candidate: URL, model: String, outputRoot: URL) async throws -> [String: Any] {
        let stamp = Int(Date().timeIntervalSince1970)
        let root = candidate.appendingPathComponent("work/partial-repair-normalpath-\(stamp)")
        let directory = outputRoot.appendingPathComponent("partial-repair-normalpath-\(stamp)")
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
        // Multi-key sort with a tie-break rule (chappy review 2026-12-20 second pass, retry after
        // a rounding-vs-truncation Gamma was fixed correctly in round 1 too): a real mistake shape
        // (the diagnosis dimension list names "ordering and tie-breaking" explicitly) that a
        // primary-key-only fix passes for some inputs and fails for others, not a logical
        // impossibility, so a correct independent derivation from the objective text alone agrees
        // with the written literal and `reverifyExpectations` has no reason to drop it.
        let gammaBuggy = "import Foundation\npublic func gammaRank(_ names: [String], _ scores: [Int]) -> [String] { return names }\n"
        let acceptance = "import Testing\n@testable import PartialKit\n\n@Test func acceptance_sanity() { #expect(1 == 1) }\n"
        let originals = ["Package.swift": packageSwift, "Sources/PartialKit/Alpha.swift": alphaBuggy,
                          "Sources/PartialKit/Gamma.swift": gammaBuggy, "Tests/PartialKitTests/AcceptanceTests.swift": acceptance]
        for (path, content) in originals {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }

        let examinerTests = """
        import Testing
        @testable import PartialKit

        @Test func examiner_alphaDoubleCase() throws {
            let observed = try (alphaDouble(5))
            #expect(observed == 10)
        }
        @Test func examiner_gammaRankCase() throws {
            let observed = try (gammaRank(["c", "b", "a"], [3, 5, 5]))
            #expect(observed == ["a", "b", "c"])
        }
        """
        let visibleTests = ["Tests/PartialKitTests/AcceptanceTests.swift": acceptance]
        let objective = "PartialKitを2ファイルで実装してください。Alpha.swift の alphaDouble は入力を2倍にして返します。"
            + "Gamma.swift の gammaRank(names, scores) は、names を対応する scores の降順で並べ替えて返します。"
            + "scores が同点の場合は、その名前同士をアルファベット順（昇順）で並べます。"
        let permitted = ["Sources/PartialKit/Alpha.swift", "Sources/PartialKit/Gamma.swift"]
        let protected: Set<String> = ["Tests/PartialKitTests/AcceptanceTests.swift"]
        let isolation = directory.appendingPathComponent("isolation")
        let target = "PartialKitTests"

        // The "before" the examiner's blind recompute reasons about: this scenario has no
        // separate builder edit step, so before == the implementation actually being examined
        // (the two seeded bugs) -- confirmFindings only uses `before` to let the model derive an
        // expected value from the request and the code, which is well-defined either way.
        let beforeMap = String(decoding: try JSONSerialization.data(
            withJSONObject: ["Sources/PartialKit/Alpha.swift": alphaBuggy, "Sources/PartialKit/Gamma.swift": gammaBuggy],
            options: [.sortedKeys]), as: UTF8.self)
        let before = "The production code BEFORE the change is the EDITABLE file map in the system message (complete; the "
            + "request may change parts of it; nothing is edited in this step).\nEDITABLE: \(beforeMap)\nREAD-ONLY: {}"

        let output = try await BatchExaminerStage.runExam(examinerTests, candidate: candidate, root: root.resolvingSymlinksInPath(),
            target: target, visibleTests: visibleTests, evidence: directory.appendingPathComponent("examiner-0"))
        let generated = BatchExaminerStage.GeneratedTests(
            tests: examinerTests, kinds: ["examiner_alphaDoubleCase": "equality", "examiner_gammaRankCase": "equality"],
            propertyRules: [:], output: output, format: "swift", statedAssumptions: [], weak: [], pruned: [],
            target: target, before: before)

        let record = BatchRunRecord(url: directory.appendingPathComponent("record.json"), start: Date(), values: [:])
        var runError: String?
        var finding: BatchExaminerStage.Finding?
        do {
            finding = try await BatchExaminerStage.confirmFindings(generated, reverificationEnabled: true, candidate: candidate,
                root: root.resolvingSymlinksInPath(), directory: directory, model: model, objective: objective,
                visibleTests: visibleTests, record: record, examineStart: InferenceEnvironment.continuousSeconds())
        } catch { runError = "confirmFindings: " + String(describing: error) }

        let confirmCheck = record["examinerCheck"] as? [String: Any]
        var result: [String: Any] = ["confirmOutcome": confirmCheck?["outcome"] as? String ?? "MISSING",
            "confirmed": finding?.confirmed ?? [], "verdicts": finding?.verdicts ?? [:],
            "examinerCheck": confirmCheck ?? [:] as [String: Any]]

        if let finding, finding.confirmed.contains("examiner_alphaDoubleCase"), finding.confirmed.contains("examiner_gammaRankCase") {
            let editor = RecordedProjectFileEditor(directory: directory.appendingPathComponent("edits"))
            var budget = RequirementCoverage.Budget()
            let isolated = IsolatedPackageExecution(candidate: candidate, root: root.resolvingSymlinksInPath(),
                taskID: "partial-repair-normalpath-\(stamp)", protectedPaths: Array(protected), stable: candidate)
            do {
                _ = try await BatchExaminerStage.repair(finding, root: root.resolvingSymlinksInPath(), directory: directory,
                    model: model, objective: objective, permitted: permitted, protected: protected, maxEdits: 2, maxLines: 50,
                    editor: editor, isolated: isolated, evidence: isolation, budget: &budget, record: record)
            } catch { runError = (runError.map { $0 + "; " } ?? "") + "repair: " + String(describing: error) }
            let repairCheck = record["examinerCheck"] as? [String: Any]
            result["repairRan"] = true
            result["repairOutcome"] = repairCheck?["outcome"] as? String ?? "MISSING"
            result["examinerCheck"] = repairCheck ?? confirmCheck ?? [:] as [String: Any]
            let alphaFinal = (try? String(contentsOf: root.appendingPathComponent("Sources/PartialKit/Alpha.swift"), encoding: .utf8)) ?? ""
            let gammaFinal = (try? String(contentsOf: root.appendingPathComponent("Sources/PartialKit/Gamma.swift"), encoding: .utf8)) ?? ""
            result["alphaFinal"] = alphaFinal
            result["gammaFinal"] = gammaFinal
            // Final-artifact correctness (chappy review 2026-12-20 second pass, (b)6/7): a
            // partial-adopt flag alone is not success -- whichever side `resolvedTests`/
            // `declinedTests` names must actually match what is on disk. Computed here, not
            // trusted from the outcome string alone, so a human reviewing outcome.json does not
            // have to re-derive it by hand.
            let resolvedTests = Set((repairCheck?["resolvedTests"] as? [String]) ?? [])
            let declinedTests = Set((repairCheck?["declinedTests"] as? [String]) ?? [])
            result["artifactCheck"] = [
                "alphaChangedFromOriginal": alphaFinal != alphaBuggy,
                "gammaChangedFromOriginal": gammaFinal != gammaBuggy,
                "alphaMarkedResolved": resolvedTests.contains("examiner_alphaDoubleCase"),
                "alphaMarkedDeclined": declinedTests.contains("examiner_alphaDoubleCase"),
                "gammaMarkedResolved": resolvedTests.contains("examiner_gammaRankCase"),
                "gammaMarkedDeclined": declinedTests.contains("examiner_gammaRankCase"),
            ]
        } else {
            // Reported, not treated as a scenario failure: whether the real confirm pipeline
            // reaches "both confirmed" from this fixed input is itself the thing being measured,
            // same spirit as this project's examiner-value experiments not assuming their own
            // conclusion.
            result["repairRan"] = false
        }
        if let runError { result["runError"] = runError }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("outcome.json"), options: .atomic)
        return result
    }
}

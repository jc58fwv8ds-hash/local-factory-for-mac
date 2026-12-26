import Foundation
import Testing
import HarnessCore
import HarnessExecution
@testable import TaskOrchestrator

let pipelineTestsEnabled = ProcessInfo.processInfo.environment["HARNESS_PIPELINE_TESTS"] == "1"

/// Phase B.1: the batch pipeline end to end with scripted model responses (no model, real isolated
/// build/test). Pins today's behaviour before the orchestrator is extracted. Serialized because the
/// pipeline keeps process-wide inference-environment state. Real sandboxed builds make these slow and load
/// the machine enough to upset timing-sensitive process tests, so they run as their own step:
/// `HARNESS_PIPELINE_TESTS=1 swift test --filter "BatchPipelineReplayTests|OrchestratedEditTests"`.
@Suite(.serialized, .enabled(if: pipelineTestsEnabled))
struct BatchPipelineReplayTests {
    actor Script {
        var plans: [String], edits: [String], prompts: [String] = []
        init(plans: [String], edits: [String]) { self.plans = plans; self.edits = edits }
        func respond(_ request: InferenceRequest) throws -> String {
            prompts.append(request.messages.map(\.content).joined(separator: "\n"))
            switch request.structuredOutput {
            case .coveragePlan?: guard !plans.isEmpty else { throw CocoaError(.featureUnsupported) }; return plans.removeFirst()
            case .structuredEditBatch?: guard !edits.isEmpty else { throw CocoaError(.featureUnsupported) }; return edits.removeFirst()
            default: throw CocoaError(.featureUnsupported)
            }
        }
        func allPrompts() -> [String] { prompts }
    }

    static let objective = "`level` は 10 以下に制限して。"
    static let meter = "public struct Meter {\n    public init() {}\n    public func level(_ v: Int) -> Int {\n        return v\n    }\n}\n"
    static let test = "import Testing\n@testable import Meter\n\n@Test func capsAtTenLevel() { #expect(Meter().level(12) == 10) }\n@Test func keepsSmallLevel() { #expect(Meter().level(3) == 3) }\n"
    static let testPath = "Tests/MeterTests/MeterAcceptanceTests.swift"
    static let sourcePath = "Sources/Meter/Meter.swift"

    let candidate = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().resolvingSymlinksInPath()

    func fixture(_ name: String, packageScope: Bool = false, mode: String? = "package") throws -> (root: URL, output: URL, cleanup: () -> Void) {
        let base = candidate.appendingPathComponent("work/b1-\(name)-\(UUID().uuidString.prefix(8))")
        let root = base.appendingPathComponent("package"), output = base.appendingPathComponent("output")
        var manifest: [String: Any] = ["objective": Self.objective, "allowedFiles": [Self.sourcePath],
            "protectedFiles": [Self.testPath], "appendOnly": [String](), "maxEdits": 2, "maxLines": 10]
        if packageScope { manifest["allowedFiles"] = nil; manifest["scopeMode"] = mode }
        var files = [
            "Package.swift": "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Meter\", targets: [\n    .target(name: \"Meter\"),\n    .testTarget(name: \"MeterTests\", dependencies: [\"Meter\"])\n])\n",
            Self.sourcePath: Self.meter, Self.testPath: Self.test,
            "task.json": String(decoding: try JSONSerialization.data(withJSONObject: manifest), as: UTF8.self)]
        if packageScope { files["Sources/Meter/Display.swift"] = "public enum Display { public static func show(_ v: Int) -> String { \"\\(v)\" } }\n" }
        for (path, content) in files {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        return (root.resolvingSymlinksInPath(), output, { try? FileManager.default.removeItem(at: base) })
    }

    static func plan() -> String {
        let ids = ObjectiveClauses.segment(objective).filter(\.mandatoryCandidate).map(\.clauseID)
        let item: [String: Any] = ["requirement": "Meter.level returns at most 10", "source_clause_ids": ids.isEmpty ? ["C1"] : ids,
            "relevant_symbols": ["Meter.level"], "editable_targets": [sourcePath], "read_only_evidence": [String](),
            "rationale": "level must clamp its input to 10", "example": "9 → 9 / 10 → 10 / 11 → 10",
            "coverage": "complete", "no_change_reason": NSNull()]
        return String(decoding: try! JSONSerialization.data(withJSONObject: ["requirements": [item]]), as: UTF8.self)
    }
    static func edit(_ old: String, _ new: String, file: String = sourcePath) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: ["edits": [["operation": "replace_exact", "file": file,
            "expected_old_text": old, "new_text": new]]]), as: UTF8.self)
    }

    func run(_ name: String, plans: [String], edits: [String], packageScope: Bool = false, mode: String? = "package") async throws
        -> (record: [String: Any], source: String, prompts: [String]) {
        let (root, output, cleanup) = try fixture(name, packageScope: packageScope, mode: mode)
        defer { cleanup() }
        let script = Script(plans: plans, edits: edits)
        try? await PilotModelSeam.$script.withValue(.init(respond: { try await script.respond($0) })) {
            try await TaskOrchestrator.runTask(candidate: candidate, root: root, key: "b1-\(name)", model: "scripted", output: output)
        }
        let record = try JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("result.json"))) as! [String: Any]
        return (record, try String(contentsOf: root.appendingPathComponent(Self.sourcePath), encoding: .utf8), await script.allPrompts())
    }

    @Test func firstPassReachesRequirementGateWithoutFinalizing() async throws {
        let (record, source, prompts) = try await run("pass", plans: [Self.plan()], edits: [Self.edit("return v", "return min(v, 10)")])
        #expect(record["phase"] as? String == "testsPassedRequirementVerificationPending", "\(record)")
        #expect(record["harnessResult"] as? String == RequirementVerification.pendingResult)
        #expect(record["testsPassedHarnessResult"] as? String == "HARNESS_PASS")
        #expect(record["modelFirstPass"] as? String == "MODEL_FIRST_PASS_PASS")
        #expect(source.contains("min(v, 10)"))
        // Protected tests never reach the builder; only the independent examiner (BatchExaminerStage) may read them, as API
        // examples, after the builder has already passed them (user decision 2026-10-07).
        #expect(!prompts.filter { !$0.contains("You are an independent examiner") }.contains { $0.contains("capsAtTenLevel") })
    }

    /// 2026-12-26, characterization before splitting runTaskLogged (監督 instruction): its two guards before the
    /// attempt loop even starts were otherwise untested. The isolation guard trips before task.json is even read —
    /// no output directory, no model call.
    @Test func rootOutsideCandidateWorkThrowsScopeBeforeAnythingElseRuns() async throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("b1-outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let output = outside.appendingPathComponent("output")
        let script = Script(plans: [], edits: [])
        do {
            try await PilotModelSeam.$script.withValue(.init(respond: { try await script.respond($0) })) {
                try await TaskOrchestrator.runTask(candidate: candidate, root: outside, key: "b1-outside", model: "scripted", output: output)
            }
            Issue.record("expected Failure.scope")
        } catch TaskOrchestrator.Failure.scope {
            // expected
        } catch { Issue.record("unexpected error: \(error)") }
        #expect(!FileManager.default.fileExists(atPath: output.path))
        #expect(await script.allPrompts().isEmpty)
    }

    /// A result.json already on disk (a run that finished, successfully or not, still occupying this output
    /// directory) stops a fresh call outright — BatchRecoveryInspector only informs the printed message, and no
    /// reapply, rollback or model call happens on this path (OrchestratorKillResumeTests covers the resume path;
    /// this is a plain second call with no prior kill).
    @Test func existingResultJSONThrowsAlreadyStartedWithoutCallingTheModel() async throws {
        let (root, output, cleanup) = try fixture("already-started")
        defer { cleanup() }
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: output.appendingPathComponent("result.json"))
        let script = Script(plans: [], edits: [])
        do {
            try await PilotModelSeam.$script.withValue(.init(respond: { try await script.respond($0) })) {
                try await TaskOrchestrator.runTask(candidate: candidate, root: root, key: "b1-already-started", model: "scripted", output: output)
            }
            Issue.record("expected Failure.alreadyStarted")
        } catch TaskOrchestrator.Failure.alreadyStarted {
            // expected
        } catch { Issue.record("unexpected error: \(error)") }
        #expect(await script.allPrompts().isEmpty)
    }

    @Test func compilerRepairRecoversAndIsNotFirstPass() async throws {
        let (record, source, _) = try await run("repair", plans: [Self.plan()],
            edits: [Self.edit("return v", "return clampToTen(v)"), Self.edit("return clampToTen(v)", "return min(v, 10)")])
        #expect(record["testsPassedHarnessResult"] as? String == "HARNESS_RECOVERED_SUCCESS", "\(record)")
        #expect(record["modelFirstPass"] as? String == "MODEL_FIRST_PASS_FAIL")
        #expect(record["modelCompilerRepair"] as? String == "MODEL_COMPILER_REPAIR_PASS")
        #expect(source.contains("min(v, 10)"))
    }

    /// A repair that fixes its error and meets another goes on (2026-11-04); the same error again stops and leaves nothing.
    @Test func aRepairThatGetsPastItsErrorMayContinue() async throws {
        let (record, source, _) = try await run("followup", plans: [Self.plan()],
            edits: [Self.edit("return v", "return clampToTen(v)"), Self.edit("return clampToTen(v)", "return clampToNine(v)"),
                    Self.edit("return clampToNine(v)", "return min(v, 10)")])
        #expect(record["testsPassedHarnessResult"] as? String == "HARNESS_RECOVERED_SUCCESS", "\(record)")
        #expect((record["recoveryActions"] as? [String])?.contains("compilerRepairFollowUp(2)") == true)
        #expect(source.contains("min(v, 10)"))
    }

    @Test func aRepeatedCompileErrorStopsAndRollsEverythingBack() async throws {
        let (record, source, _) = try await run("followup-stop", plans: [Self.plan()],
            edits: [Self.edit("return v", "return clampA(v)"), Self.edit("return clampA(v)", "return clampB(v)"),
                    Self.edit("return clampB(v)", "return  clampB(v)")])
        #expect(record["harnessResult"] as? String == "HARNESS_FAIL", "\(record)")
        #expect(record["rollbackResult"] as? String == RollbackOutcome.ATTEMPTED_SUCCESS.rawValue, "\(record)")
        #expect(source == Self.meter)
    }

    @Test func wrongBehaviourIsReplannedThenRepeatedReplanFailsAndRollsBack() async throws {
        let wrong = Self.edit("return v", "return min(v, 9)")
        let (record, source, _) = try await run("fail", plans: [Self.plan(), Self.plan(), Self.plan()],
            edits: [wrong, wrong, wrong])
        #expect(record["harnessResult"] as? String == "HARNESS_FAIL", "\(record)")
        #expect((record["recoveryActions"] as? [String])?.contains("requirementReplan") == true)
        #expect((record["recoveryActions"] as? [String])?.contains("repeatedReplan") == true)
        #expect(record["phase"] as? String == "failed:replanRepeated", "\(record)")
        #expect(record["rollbackResult"] as? String == RollbackOutcome.ATTEMPTED_SUCCESS.rawValue, "\(record)")
        #expect(source == Self.meter)                                        // no edit left behind
    }

    /// A run stopped by its timeout is the candidate's own hang: one runtime repair, then the task ends (2026-12-19).
    @Test func hangingTestRunIsRecordedAsTimeoutNotCompile() async throws {
        // Both edits build, then never return.
        let (record, source, prompts) = try await run("hang", plans: [Self.plan()],
            edits: [Self.edit("return v", "while v >= 0 { _ = v }\n        return min(v, 10)"),
                    Self.edit("return v", "var n = v\n        repeat { n = min(n, 10) } while n <= 10\n        return n")])
        let attempts = record["attempts"] as? [[String: Any]] ?? []
        #expect(attempts.map { $0["firstCompile"] as? String } == ["PASS", "PASS"], "\(record)")
        #expect(attempts.map { $0["verificationFailureClass"] as? String } == ["TEST_TIMEOUT", "TEST_TIMEOUT"])
        #expect(record["recoveryActions"] as? [String] == ["runtimeRepair"])
        #expect(prompts.last?.contains("Classification: TEST_TIMEOUT") == true)
        #expect(record["phase"] as? String == "failed:verification")
        #expect(record["harnessResult"] as? String == "HARNESS_FAIL")
        #expect(record["rollbackResult"] as? String == RollbackOutcome.ATTEMPTED_SUCCESS.rawValue)
        #expect(source == Self.meter)
    }

    @Test func ambiguousAnchorIsRepairedOnceAndCountsAsRecovered() async throws {
        let (record, source, prompts) = try await run("anchor", plans: [Self.plan()],
            edits: [Self.edit("public", "public "), Self.edit("return v", "return min(v, 10)")])
        #expect(record["phase"] as? String == "testsPassedRequirementVerificationPending", "\(record)")
        #expect(record["testsPassedHarnessResult"] as? String == "HARNESS_RECOVERED_SUCCESS")
        #expect(record["modelFirstPass"] as? String == "MODEL_FIRST_PASS_FAIL")
        #expect((record["recoveryActions"] as? [String])?.contains("anchorRepair") == true)
        #expect(prompts.last { $0.contains("anchor did not occur exactly once") }?.contains("occurs 3 times") == true)
        #expect(source.contains("min(v, 10)"))
    }

    @Test func packageScopeMakesEveryProductionFileEditableAndKeepsTestsProtected() async throws {
        let (record, source, prompts) = try await run("package", plans: [Self.plan()],
            edits: [Self.edit("return v", "return min(v, 10)")], packageScope: true)
        #expect(record["scopeSource"] as? String == "package", "\(record)")
        #expect(record["permittedFiles"] as? [String] == ["Sources/Meter/Display.swift", Self.sourcePath])
        #expect(record["phase"] as? String == "testsPassedRequirementVerificationPending")
        #expect(record["targetDiscoveryCount"] as? Int == 0)
        #expect(source.contains("min(v, 10)"))
        #expect(!prompts.filter { !$0.contains("You are an independent examiner") }.contains { $0.contains("capsAtTenLevel") })        // protected tests still never reach the model
    }

    @Test func packageScopeIsTheDefaultAndSelectorRemainsAvailable() async throws {
        let (implicit, _, _) = try await run("default-scope", plans: [Self.plan()],
            edits: [Self.edit("return v", "return min(v, 10)")], packageScope: true, mode: nil)
        #expect(implicit["scopeSource"] as? String == "package", "\(implicit)")
        let (selector, _, _) = try await run("selector-scope", plans: [Self.plan(), Self.plan()],
            edits: [Self.edit("return v", "return min(v, 10)")], packageScope: true, mode: "selector")
        #expect(selector["scopeSource"] as? String == "contextSelector", "\(selector)")
    }

    @Test func editToProtectedTestIsRejected() async throws {
        // The refusal is shown once (proposalRepair); aiming at the same protected file again ends the task.
        let (record, source, prompts) = try await run("protected", plans: [Self.plan()],
            edits: [Self.edit("#expect(Meter().level(12) == 10)", "#expect(true)", file: Self.testPath),
                    Self.edit("#expect(Meter().level(12) == 10)", "#expect(12 > 10)", file: Self.testPath)])
        let refusal = "it edited protected files that must not change: \(Self.testPath)"
        #expect(record["harnessResult"] as? String == "HARNESS_FAIL", "\(record)")
        #expect(record["phase"] as? String == "failed:proposal")
        #expect((record["proposalRejection"] as? String)?.contains(refusal) == true)
        #expect(record["recoveryActions"] as? [String] == ["proposalRepair"])
        #expect(record["modelProposalCount"] as? Int == 2)
        #expect(prompts.last?.contains(refusal) == true)
        #expect(source == Self.meter)
    }

    // 2026-12-15 recovery paths: a rejected edit list, a repeated replan, and a plan that
    // fails for a new reason after a replan each get one bounded observation round.
    @Test func oversizedProposalIsRejectedWithCountsThenReproposed() async throws {
        let wholeFile = Self.edit(Self.meter, Self.meter.replacingOccurrences(of: "return v", with: "return min(v, 10)"))
        let (record, source, prompts) = try await run("proposal-repair", plans: [Self.plan()],
            edits: [wholeFile, Self.edit("return v", "return min(v, 10)")])
        #expect(record["phase"] as? String == "testsPassedRequirementVerificationPending", "\(record)")
        #expect((record["recoveryActions"] as? [String])?.contains("proposalRepair") == true)
        #expect(prompts.contains { $0.contains("edit list was rejected") && $0.contains("at most 10") })
        #expect(source.contains("min(v, 10)"))
    }

    @Test func repeatedReplanIsShownTheRepetitionThenRecovers() async throws {
        let wrong = Self.edit("return v", "return min(v, 9)")
        let (record, source, prompts) = try await run("repeated-replan",
            plans: [Self.plan(), Self.plan(), Self.plan()],
            edits: [wrong, wrong, Self.edit("return v", "return min(v, 10)")])
        #expect(record["phase"] as? String == "testsPassedRequirementVerificationPending", "\(record)")
        #expect((record["recoveryActions"] as? [String])?.contains("repeatedReplan") == true)
        #expect(prompts.contains { $0.contains("reproduced the rejected change exactly") })
        #expect(source.contains("min(v, 10)"))
    }

    @Test func planFailingForANewReasonAfterReplanGetsOneMoreRound() async throws {
        let ids = ObjectiveClauses.segment(Self.objective).filter(\.mandatoryCandidate).map(\.clauseID)
        let incomplete: [String: Any] = ["requirements": [["requirement": "Meter.level returns at most 10",
            "source_clause_ids": ids.isEmpty ? ["C1"] : ids, "relevant_symbols": ["Meter.level"],
            "editable_targets": [String](), "read_only_evidence": [String](), "rationale": "clamp",
            "coverage": "incomplete", "no_change_reason": ""]]]
        let incompleteJSON = String(decoding: try JSONSerialization.data(withJSONObject: incomplete), as: UTF8.self)
        let (record, source, prompts) = try await run("clause-followup",
            plans: ["not json", incompleteJSON, Self.plan()],
            edits: [Self.edit("return v", "return min(v, 10)")])
        #expect(record["phase"] as? String == "testsPassedRequirementVerificationPending", "\(record)")
        let actions = record["recoveryActions"] as? [String] ?? []
        #expect(actions.contains("clauseReplan(planUnavailable)"))
        #expect(actions.contains("clauseReplan(requirementWithoutTargetOrReason)"))
        // Observations accumulate: the third plan prompt still carries the first refusal.
        #expect(prompts.last { $0.contains("Plan before editing") }?.contains("could not be read as the required JSON") == true)
        #expect(source.contains("min(v, 10)"))
    }

    // 2026-12-23 (Stage 4): the examination and the repair after it, on frozen examiner tests.
    static let examinerTests = """
        import Testing
        @testable import Meter

        @Test func examiner_negative() {
            #expect(Meter().level(-4) == 0)
        }
        @Test func examiner_nine() {
            #expect(Meter().level(9) == 9)
        }

        """

    /// `body` replaces the package's `return v` and must pass the visible tests.
    func examination(_ name: String, body: String, output: String) async throws -> [String: Any] {
        let (root, directory, cleanup) = try fixture(name)
        defer { cleanup() }
        try Self.meter.replacingOccurrences(of: "return v", with: body)
            .write(to: root.appendingPathComponent(Self.sourcePath), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let record = BatchRunRecord(url: directory.appendingPathComponent("record.json"), start: Date(), values: [:])
        let finding = try await BatchExaminerStage.confirmFindings(
            .init(tests: Self.examinerTests, kinds: ["examiner_negative": "expect", "examiner_nine": "expect"], propertyRules: [:],
                  output: output, format: "compact", statedAssumptions: [], weak: [], pruned: [], target: "MeterTests", before: ""),
            reverificationEnabled: false, candidate: candidate, root: root, directory: directory, model: "scripted",
            objective: Self.objective, visibleTests: [Self.testPath: Self.test], record: record, examineStart: 0)
        #expect(finding == nil)
        return try #require(record["examinerCheck"] as? [String: Any])
    }

    @Test func anExaminationStoppedAtTheTimeLimitIsIncompleteNotPassed() async throws {
        let check = try await examination("exam-hang", body: "while v < 0 { _ = v }\n        return min(v, 10)", output: "")
        #expect(check["outcome"] as? String == "examinerIncomplete", "\(check)")
        #expect(check["unfinished"] as? [String] == ["examiner_negative"])
    }

    @Test func anExaminationThatFinishesTestByTestIsPassed() async throws {
        let check = try await examination("exam-pass", body: "return max(0, min(v, 10))", output: "")
        #expect(check["outcome"] as? String == "examinerPassed", "\(check)")
        #expect(check["unfinished"] as? [String] == [])
    }

    func repair(_ name: String, edits: [String]) async throws -> (check: [String: Any], source: String, prompts: [String], accepted: Int) {
        let (root, directory, cleanup) = try fixture(name)
        defer { cleanup() }
        try Self.capped.write(to: root.appendingPathComponent(Self.sourcePath), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let record = BatchRunRecord(url: directory.appendingPathComponent("record.json"), start: Date(), values: [:])
        let finding = BatchExaminerStage.Finding(feedback: "level(-4) must be 0", confirmed: ["examiner_negative"],
            verdicts: ["examiner_negative": "code_wrong"], examples: [], tests: Self.examinerTests, target: "MeterTests",
            visibleTests: [Self.testPath: Self.test], candidate: candidate, entries: [], invariantRules: [], passing: ["examiner_nine"])
        let script = Script(plans: [], edits: edits)
        let accepted = try await PilotModelSeam.$script.withValue(.init(respond: { try await script.respond($0) })) {
            var budget = RequirementCoverage.Budget()
            return try await BatchExaminerStage.repair(finding, root: root, directory: directory, model: "scripted",
                objective: Self.objective, permitted: [Self.sourcePath], protected: [Self.testPath], maxEdits: 2, maxLines: 10,
                editor: RecordedProjectFileEditor(directory: directory.appendingPathComponent("edits")),
                isolated: IsolatedPackageExecution(candidate: candidate, root: root, taskID: "b1-\(name)",
                                                   protectedPaths: [Self.testPath], stable: candidate),
                evidence: directory.appendingPathComponent("isolation"), budget: &budget, record: record)
        }
        return (try #require(record["examinerCheck"] as? [String: Any]),
                try String(contentsOf: root.appendingPathComponent(Self.sourcePath), encoding: .utf8), await script.allPrompts(), accepted.count)
    }
    static let capped = meter.replacingOccurrences(of: "return v", with: "return min(v, 10)")

    @Test func aFixThatBreaksAPassingExaminerTestIsNotKeptAndTheNextRoundIsTold() async throws {
        let (check, source, prompts, accepted) = try await repair("repair-breaks", edits: [
            Self.edit("return min(v, 10)", "return v < 0 ? 0 : (v > 3 ? 10 : v)"),
            Self.edit("return v < 0 ? 0 : (v > 3 ? 10 : v)", "return max(0, min(v, 10))")])
        let rounds = try #require(check["repairRounds"] as? [[String: Any]])
        #expect(check["outcome"] as? String == "applied round 2", "\(check)")
        #expect(rounds.map { $0["outcome"] as? String } == ["examinerTestsBroken", "applied"])
        #expect(rounds.first?["broken"] as? [String] == ["examiner_nine"])
        #expect(prompts.last?.contains("it broke tests that passed before it") == true)
        #expect(prompts.last?.contains("Meter().level(9) == 9") == true)
        #expect(source.contains("max(0, min(v, 10))"))
        #expect(accepted > 0)
    }

    @Test func fixesThatOnlyTradeOneFailureForAnotherAreRolledBack() async throws {
        let (check, source, _, accepted) = try await repair("repair-trades", edits: [
            Self.edit("return min(v, 10)", "return v < 0 ? 0 : (v > 3 ? 10 : v)"),
            Self.edit("return v < 0 ? 0 : (v > 3 ? 10 : v)", "if v == 9 { return 8 }\n        return max(0, min(v, 10))"),
            Self.edit("if v == 9 { return 8 }", "let odd = [9: 7, 7: 9]\n        if let other = odd[v] { return other }")])
        let rounds = try #require(check["repairRounds"] as? [[String: Any]])
        #expect((check["outcome"] as? String)?.hasPrefix("rolledBack round 3 (examiner tests that passed before no longer pass") == true, "\(check)")
        #expect(rounds.map { $0["outcome"] as? String } == Array(repeating: "examinerTestsBroken", count: 3))
        #expect(source == Self.capped)
        #expect(accepted == 0)
    }
}

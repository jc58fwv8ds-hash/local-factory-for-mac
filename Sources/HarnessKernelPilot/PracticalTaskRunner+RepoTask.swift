import Foundation
import HarnessCore
import HarnessExecution
import TaskOrchestrator

extension PracticalTaskRunner {
    // MARK: - Existing repository

    static func runRepoTask(arguments: [String]) async throws {
        // Trailing key=value options (clarify=self|oracle[, clarifyReference=<path>]) are stripped
        // before the positional-argument count check below, so a call with no options behaves
        // exactly as before (eval/realistic25-20261227/CLARIFY-WIRING-AUDIT-20261227.md: the wiring
        // must not change existing --practical-repo-task behavior when unused).
        var positional = arguments
        var clarifyOptions: [String: String] = [:]
        while let last = positional.last, let eq = last.firstIndex(of: "="),
              last[last.startIndex..<eq].range(of: #"^[a-zA-Z]+$"#, options: .regularExpression) != nil {
            clarifyOptions[String(last[last.startIndex..<eq])] = String(last[last.index(after: eq)...])
            positional.removeLast()
        }
        guard Set(clarifyOptions.keys).isSubset(of: ["clarify", "clarifyReference"]),
              clarifyOptions["clarify"].map({ ["self", "oracle"].contains($0) }) ?? true,
              (clarifyOptions["clarify"] == "oracle") == (clarifyOptions["clarifyReference"] != nil) else {
            throw Failure.arguments(
                "trailing options must be clarify=self|oracle, with clarifyReference=<path> required iff clarify=oracle")
        }
        let arguments = positional
        // 12 args = the two extra trailing ones are a holdout pair (source file, destination path
        // inside repoRoot): dropped in and re-verified only after the agent's own verification
        // already passed, mirroring --suite-task's holdout mechanism (SuiteTaskRunner.swift) for a
        // path that otherwise has no hidden-test detector at all (eval/detector-audit-20261227).
        // 11 is deliberately not accepted: a holdout pair is only meaningful together.
        guard [9, 10, 12].contains(arguments.count) else {
            throw Failure.arguments(
                "--practical-repo-task <repoRoot> <instructionFile> <model> "
                    + "<evidenceDir> <verifyCommandsJSON> <allowedPrefixesCSV> "
                    + "<protectedCSV> [allowedExtensionsCSV] "
                    + "[holdoutTestFile holdoutDestinationRelativePath] "
                    + "[clarify=self|oracle] [clarifyReference=<path>]")
        }
        let root = URL(fileURLWithPath: arguments[2])
            .standardizedFileURL.resolvingSymlinksInPath()
        let instruction = try readInstruction(arguments[3])
        let model = arguments[4]
        let evidence = try prepareEvidence(arguments[5])
        let verify = try JSONDecoder().decode(
            [[String]].self, from: Data(contentsOf: URL(fileURLWithPath: arguments[6])))
        guard !verify.isEmpty, verify.allSatisfy({ !$0.isEmpty }) else {
            throw Failure.arguments("verifyCommandsJSON must be a non-empty [[String]]")
        }
        // Comma-separated so a change that legitimately spans several
        // directories (source + integration + settings) is expressible;
        // a single prefix keeps working unchanged.
        let allowedPrefixes = arguments[7]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !allowedPrefixes.isEmpty,
              allowedPrefixes.allSatisfy({ !$0.hasPrefix("/") && !$0.contains("..") }) else {
            throw Failure.arguments("allowedPrefixesCSV must list relative prefixes")
        }
        let allowedExtensions = Set(
            (arguments.count >= 10 ? arguments[9] : "swift")
                .split(separator: ",")
                .map {
                    $0.trimmingCharacters(in: .whitespaces)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                        .lowercased()
                }
                .filter { !$0.isEmpty })
        guard !allowedExtensions.isEmpty,
              allowedExtensions.allSatisfy({
                  $0.range(of: #"^[a-z0-9]+$"#, options: .regularExpression) != nil
              }) else {
            throw Failure.arguments("allowedExtensionsCSV must list plain extensions")
        }
        let protected = arguments[8].split(separator: ",").map(String.init)
        let protectedPrefixes = protected.filter { $0.hasSuffix("/") }
        let protectedExact = Set(protected.filter { !$0.hasSuffix("/") })
        var holdout: (source: URL, destination: String)?
        if arguments.count == 12 {
            let destination = arguments[11]
            guard !destination.hasPrefix("/"), !destination.contains("..") else {
                throw Failure.arguments("holdoutDestinationRelativePath must be a relative path")
            }
            holdout = (URL(fileURLWithPath: arguments[10]), destination)
        }

        var summary: [String: Any] = [
            "mode": "repo-task",
            "repoRoot": root.path,
            "verifyCommands": verify,
            "allowedPrefixes": allowedPrefixes,
            "allowedExtensions": allowedExtensions.sorted(),
            "protected": protected,
        ]
        // Pre-build clarify pass (same two existing ClarifyStage modes used by --suite-task; no new
        // logic). Omitting clarify= entirely leaves this instruction untouched, matching the
        // pre-wiring behavior exactly (eval/realistic25-20261227/CLARIFY-WIRING-AUDIT-20261227.md).
        var clarifiedInstruction = instruction
        if let mode = clarifyOptions["clarify"] {
            var reference: [String: String] = [:]
            if mode == "oracle" {
                struct Reference: Decodable { let reference: [String: String]; let rationale: String }
                let decoded = try JSONDecoder().decode(
                    Reference.self, from: Data(contentsOf: URL(fileURLWithPath: clarifyOptions["clarifyReference"]!)))
                reference = decoded.reference
                reference["(作者のメモ)"] = decoded.rationale
            }
            let sources = ClarifyQuestions.sources(in: root)
            let files = Dictionary(uniqueKeysWithValues: sources.map { ($0.path, $0.content) })
            // A transient model-call failure here (e.g. emptyResponse) must not crash the whole
            // run before any evidence is written -- same precedent as SuiteTaskRunner.swift's
            // clarifyError, which falls back to the unmodified instruction rather than throwing.
            do {
                let clarified = try await ClarifyStage.clarify(
                    objective: instruction, files: files, protected: protected, model: model,
                    mode: mode, reference: reference)
                clarifiedInstruction = ClarifyQuestions.objective(instruction, with: clarified)
                summary["clarify"] = [
                    "mode": mode,
                    "questions": clarified.map { ["q": $0.question, "a": $0.answer] },
                    // 2026-12-28, chappy実コード監査: an empty "questions" array alone no longer has to mean
                    // "decided there was nothing to ask" -- distinguishes it from an unparseable response.
                    "generationOutcome": String(describing: ClarifyStage.lastGenerationOutcome),
                ]
            } catch {
                summary["clarify"] = ["mode": mode, "error": String(describing: error)]
            }
        }
        let context = """
        これは既存リポジトリです。まず構造とREADME、関係するコードとテストを自分で読んでから編集してください。
        編集できるのは \(allowedPrefixes.joined(separator: "、")) 配下の \(allowedExtensions.sorted().map { ".\($0)" }.joined(separator: "、")) ファイルだけです。保護対象（\(protected.joined(separator: ", "))）は編集できません。
        検証コマンドは編集のたびにハーネスが実行します（ビルドとテスト）。既存の振る舞いを壊さないでください。
        """
        do {
            let options = loopOptions()
            let loop = AgentLoop(
                root: root, instruction: clarifiedInstruction, context: context, model: model,
                evidence: evidence, verifyCommands: verify,
                policy: EditPolicy(
                    allowedPrefixes: allowedPrefixes,
                    allowedExtensions: allowedExtensions,
                    protectedPrefixes: protectedPrefixes,
                    protectedExact: protectedExact
                ),
                stagedAfterFreeze: ProcessInfo.processInfo
                    .environment["PRACTICAL_STAGED"] == "1",
                stateSummaryPath: options.stateSummaryPath,
                baselinePath: options.baselinePath,
                acceptanceTests: options.acceptanceTests,
                captureBaseline: options.captureBaseline
            )
            let outcome = try await loop.run()
            summary.merge(outcome) { _, new in new }
            if let holdout {
                // Dropped in only now, after the agent's own (visible-tests-only) verification
                // already passed -- the model never saw this file. Re-runs the identical
                // verifyCommands the agent itself used (AgentLoop.verify, not a reimplementation),
                // so this measures the real verify path, not a second guess at it.
                let destinationURL = root.appendingPathComponent(holdout.destination)
                try FileManager.default.createDirectory(
                    at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: holdout.source, to: destinationURL)
                let holdoutRound = ((outcome["verifyRounds"] as? [Any])?.count ?? 0) + 1
                let holdoutCheck = await loop.verify(round: holdoutRound)
                summary["holdoutVerifyPassed"] = holdoutCheck.passed
                summary["holdoutExitCodes"] = holdoutCheck.exitCodes
                try? holdoutCheck.report.write(
                    to: evidence.appendingPathComponent("holdout-verify.log"), atomically: true, encoding: .utf8)
                // Vocabulary matches SuiteTaskRunner.swift's holdout fields (testsPassed/holdout/
                // proxySuccess/falseSuccess) so a reader already familiar with --suite-task's kpi.json
                // does not need a second vocabulary for the same concept on this path.
                summary["proxySuccess"] = holdoutCheck.passed
                summary["falseSuccess"] = !holdoutCheck.passed
            }
            summary["gitDiffStat"] = await gitOutput(
                ["diff", "--stat"], root: root, evidence: evidence, name: "final-diff-stat.txt")
            _ = await gitOutput(
                ["diff"], root: root, evidence: evidence, name: "final.diff")
            _ = await gitOutput(
                ["status", "--porcelain"], root: root, evidence: evidence,
                name: "final-status.txt")
            try writeSummary(summary, evidence: evidence)
            print("Practical repo-task run finished: \(root.path)")
        } catch {
            summary["error"] = String(describing: error)
            _ = await gitOutput(
                ["diff"], root: root, evidence: evidence, name: "final.diff")
            try? writeSummary(summary, evidence: evidence)
            throw error
        }
    }

    private static func gitOutput(
        _ arguments: [String], root: URL, evidence: URL, name: String
    ) async -> String {
        let runner = BoundedCommandRunner(timeout: .seconds(60), maximumOutputBytes: 2_000_000)
        let result = try? await runner.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/git"),
            arguments: arguments, currentDirectoryURL: root)
        let text = result?.output ?? ""
        try? text.write(
            to: evidence.appendingPathComponent(name), atomically: true, encoding: .utf8)
        return text
    }
}

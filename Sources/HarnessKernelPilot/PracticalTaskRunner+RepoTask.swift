import Foundation
import HarnessCore
import HarnessExecution

extension PracticalTaskRunner {
    // MARK: - Existing repository

    static func runRepoTask(arguments: [String]) async throws {
        guard (9...10).contains(arguments.count) else {
            throw Failure.arguments(
                "--practical-repo-task <repoRoot> <instructionFile> <model> "
                    + "<evidenceDir> <verifyCommandsJSON> <allowedPrefixesCSV> "
                    + "<protectedCSV> [allowedExtensionsCSV]")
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

        var summary: [String: Any] = [
            "mode": "repo-task",
            "repoRoot": root.path,
            "verifyCommands": verify,
            "allowedPrefixes": allowedPrefixes,
            "allowedExtensions": allowedExtensions.sorted(),
            "protected": protected,
        ]
        let context = """
        これは既存リポジトリです。まず構造とREADME、関係するコードとテストを自分で読んでから編集してください。
        編集できるのは \(allowedPrefixes.joined(separator: "、")) 配下の \(allowedExtensions.sorted().map { ".\($0)" }.joined(separator: "、")) ファイルだけです。保護対象（\(protected.joined(separator: ", "))）は編集できません。
        検証コマンドは編集のたびにハーネスが実行します（ビルドとテスト）。既存の振る舞いを壊さないでください。
        """
        do {
            let options = loopOptions()
            let outcome = try await AgentLoop(
                root: root, instruction: instruction, context: context, model: model,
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
            ).run()
            summary.merge(outcome) { _, new in new }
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

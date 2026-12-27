import Foundation
import HarnessCore
import HarnessExecution
import TaskOrchestrator

/// Practical end-to-end entry points (2026-12-17): the two things a person
/// actually asks the Factory for, driven through one generic agent loop.
///
/// - `--practical-new-app <parentDir> <productName> <displayName>
///    <instructionFile> <model> <evidenceDir>
///    [acceptanceTestFile] [extraVerifyCommandsJSON]` — scaffold a new
///    iPhone app at a permanent location, let the model implement the
///    instruction (multi-file), verify by building (plus, when supplied,
///    protected acceptance tests copied into the test target and extra
///    verification commands), repair from the diagnostics, then install
///    and launch on the connected iPhone through
///    `LocalPhysicalDeviceService`. A build alone does not prove the
///    requested behaviour exists, so callers that can state acceptance
///    criteria should supply them; the model may read the tests but the
///    edit policy keeps it out of the test target.
/// - `--practical-repo-task <repoRoot> <instructionFile> <model>
///    <evidenceDir> <verifyCommandsJSON> <allowedPrefixesCSV>
///    <protectedCSV> [allowedExtensionsCSV]` —
///    hand the model an existing repository: it reads the structure and code
///    itself through the read-only `ObservationToolbox`, edits (including
///    deletions, inside the same policy), and the harness runs the
///    verification commands (build/tests) after every edit batch,
///    returning the diagnostics for repair until they pass. Multiple
///    prefixes and non-Swift extensions are supported so a real
///    multi-directory change is not forced into one folder.
///
/// The harness owns execution, observation and the safety boundary only:
/// path jail, edit policy (allowed prefix / extensions / protected paths),
/// budgets, verification, and the evidence record. What to read, what to
/// change and how to repair a failure are the model's decisions. Nothing
/// here knows any particular app, repository or task.
enum PracticalTaskRunner {
    enum Failure: Error, CustomStringConvertible {
        case arguments(String)
        case agent(String)
        case device(String)

        var description: String {
            switch self {
            case .arguments(let detail): "arguments: \(detail)"
            case .agent(let detail): "agent: \(detail)"
            case .device(let detail): "device: \(detail)"
            }
        }
    }

    struct EditPolicy: Sendable {
        /// Edit paths must start with one of these (empty = anywhere in jail).
        var allowedPrefixes: [String]
        var allowedExtensions: Set<String>
        /// Paths under these prefixes, or exactly these, are never editable.
        var protectedPrefixes: [String]
        var protectedExact: Set<String>

        func violation(for path: String) -> String? {
            if protectedExact.contains(path) { return "\(path) は保護対象で編集できない" }
            if let hit = protectedPrefixes.first(where: { path.hasPrefix($0) }) {
                return "\(path) は保護対象（\(hit)）で編集できない"
            }
            if !allowedPrefixes.isEmpty,
               !allowedPrefixes.contains(where: { path.hasPrefix($0) }) {
                return "\(path) は編集可能範囲（\(allowedPrefixes.joined(separator: ", "))）の外"
            }
            let ext = (path as NSString).pathExtension.lowercased()
            if !allowedExtensions.contains(ext) {
                return "\(path) の拡張子は編集対象外（\(allowedExtensions.sorted().joined(separator: ", ")) のみ）"
            }
            return nil
        }
    }

    // MARK: - New app

    static func runNewApp(arguments: [String]) async throws {
        guard (8...10).contains(arguments.count) else {
            throw Failure.arguments(
                "--practical-new-app <parentDir> <productName> <displayName> "
                    + "<instructionFile> <model> <evidenceDir> "
                    + "[acceptanceTestFile] [extraVerifyCommandsJSON]")
        }
        let parent = URL(fileURLWithPath: arguments[2]).standardizedFileURL
        let productName = arguments[3]
        let displayName = arguments[4]
        let instruction = try readInstruction(arguments[5])
        let model = arguments[6]
        let evidence = try prepareEvidence(arguments[7])
        let acceptanceTestFile = arguments.count >= 9 && !arguments[8].isEmpty
            ? arguments[8] : nil
        let extraVerifyFile = arguments.count >= 10 ? arguments[9] : nil

        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let scaffold = try AppleAppScaffolder().create(AppleAppScaffoldRequest(
            parentDirectoryPath: parent.path,
            productName: productName,
            displayName: displayName
        ))
        let root = URL(fileURLWithPath: scaffold.rootPath).standardizedFileURL
        print("Scaffolded \(productName) at \(root.path)")

        // Protected acceptance tests: copied into the test target before
        // the model starts. The edit policy only allows the app folder,
        // so the model can read the criteria but cannot weaken them.
        var acceptanceRelativePath: String?
        if let acceptanceTestFile {
            let source = URL(fileURLWithPath: acceptanceTestFile)
            let contents = try String(contentsOf: source, encoding: .utf8)
            guard !contents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  contents.utf8.count <= 200_000 else {
                throw Failure.arguments("acceptance test file is empty or too large")
            }
            acceptanceRelativePath = "\(productName)Tests/AcceptanceTests.swift"
            let destination = root.appendingPathComponent(acceptanceRelativePath!)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try contents.write(to: destination, atomically: true, encoding: .utf8)
            print("Installed protected acceptance tests at \(acceptanceRelativePath!)")
        }

        var verify: [[String]] = [[
            "xcodebuild", "build",
            "-project", root.appendingPathComponent("\(productName).xcodeproj").path,
            "-scheme", productName,
            "-destination", "generic/platform=iOS",
            "-derivedDataPath", evidence.appendingPathComponent("derived").path,
            "CODE_SIGNING_ALLOWED=NO",
        ]]
        if let extraVerifyFile {
            let extra = try JSONDecoder().decode(
                [[String]].self,
                from: Data(contentsOf: URL(fileURLWithPath: extraVerifyFile)))
            guard extra.allSatisfy({ !$0.isEmpty }) else {
                throw Failure.arguments(
                    "extraVerifyCommandsJSON must be a [[String]] of non-empty commands")
            }
            // Placeholders keep caller-supplied commands independent of
            // where this run happened to scaffold the project.
            verify += extra.map { command in
                command.map { argument in
                    argument
                        .replacingOccurrences(of: "{root}", with: root.path)
                        .replacingOccurrences(of: "{product}", with: productName)
                        .replacingOccurrences(of: "{evidence}", with: evidence.path)
                }
            }
        }
        var summary: [String: Any] = [
            "mode": "new-app",
            "productName": productName,
            "displayName": displayName,
            "projectRoot": root.path,
            "scaffoldedFiles": scaffold.createdRelativePaths,
            "verifyCommands": verify,
        ]
        if let acceptanceRelativePath {
            summary["acceptanceTests"] = acceptanceRelativePath
        }
        let acceptanceNote = acceptanceRelativePath.map {
            "受け入れテストが \($0) にあります。読んで満たしてください。テスト側は編集できません。"
                + "検証はビルドに加えて受け入れテスト等の追加検証も含み、全て合格して初めて完了です。"
        } ?? "検証は xcodebuild によるiOS向けビルドです。"
        let context = """
        これは新規iPhoneアプリ「\(displayName)」のプロジェクトです。SwiftUIの雛形が用意されています。
        アプリのソースは \(productName)/ フォルダ配下に置きます（フォルダ同期のため、新規ファイルは自動でビルド対象になります）。
        既存の雛形ファイル（ContentView.swift、\(productName)App.swift など）は書き換えて構いません。
        \(acceptanceNote)
        検証が通ったら、実機へのインストールと起動はハーネスが行います。
        """
        do {
            let options = loopOptions()
            let outcome = try await AgentLoop(
                root: root, instruction: instruction, context: context, model: model,
                evidence: evidence, verifyCommands: verify,
                policy: EditPolicy(
                    allowedPrefixes: ["\(productName)/"],
                    allowedExtensions: ["swift"],
                    protectedPrefixes: [], protectedExact: []
                ),
                stagedAfterFreeze: true,
                stateSummaryPath: options.stateSummaryPath,
                baselinePath: options.baselinePath,
                acceptanceTests: options.acceptanceTests,
                captureBaseline: options.captureBaseline
            ).run()
            summary.merge(outcome) { _, new in new }

            let device = try await installOnDevice(root: root, evidence: evidence)
            summary["device"] = device
            try writeSummary(summary, evidence: evidence)
            print("Practical new-app run finished: \(root.path)")
        } catch {
            summary["error"] = Self.errorSummaryText(error)
            try? writeSummary(summary, evidence: evidence)
            throw error
        }
    }

    /// `--practical-install <projectRoot> <evidenceDir>`: build, install
    /// and launch an existing project on the connected iPhone.
    static func runInstall(arguments: [String]) async throws {
        guard arguments.count == 4 else {
            throw Failure.arguments("--practical-install <projectRoot> <evidenceDir>")
        }
        let root = URL(fileURLWithPath: arguments[2]).standardizedFileURL
        let evidence = try prepareEvidence(arguments[3])
        var summary: [String: Any] = ["mode": "install", "projectRoot": root.path]
        do {
            summary["device"] = try await installOnDevice(root: root, evidence: evidence)
            try writeSummary(summary, evidence: evidence)
        } catch {
            summary["error"] = Self.errorSummaryText(error)
            try? writeSummary(summary, evidence: evidence)
            throw error
        }
    }

    private static func installOnDevice(root: URL, evidence: URL) async throws -> [String: Any] {
        let service = LocalPhysicalDeviceService()
        let devices = try await service.listDevices()
        guard let device = devices.first(where: { $0.reachability != .unavailable })
            ?? devices.first else {
            throw Failure.device("接続中のiPhoneが見つからない")
        }
        print("Device: \(device.name) (\(device.modelName), iOS \(device.osVersion))")
        let readiness = try await service.inspect(rootPath: root.path, device: device)
        guard readiness.canRun else {
            throw Failure.device(
                "実機インストールの準備が整っていない: "
                    + readiness.requirements.map(\.title).joined(separator: "、"))
        }
        var stages: [String] = []
        let report = try await service.run(rootPath: root.path, device: device) { stage in
            print("… \(stage.displayName)")
        }
        stages = ["preparing", "building", "installing", "launching"]
        var record: [String: Any] = [
            "status": "installed-and-launched",
            "deviceName": report.deviceName,
            "modelName": device.modelName,
            "osVersion": device.osVersion,
            "productName": report.productName,
            "bundleIdentifier": report.bundleIdentifier,
            "stages": stages,
            "finishedAt": ISO8601DateFormatter().string(from: report.finishedAt),
        ]
        if let profile = report.profile {
            record["profileExpiresAt"] = ISO8601DateFormatter().string(from: profile.expiresAt)
        }
        if let watchProblem = report.watchProblem {
            record["watchProblem"] = watchProblem
        }
        try JSONSerialization.data(
            withJSONObject: record, options: [.prettyPrinted, .sortedKeys]
        ).write(to: evidence.appendingPathComponent("device.json"), options: .atomic)
        print("Installed and launched \(report.bundleIdentifier) on \(report.deviceName)")
        return record
    }

    // MARK: - Shared plumbing

    /// Continuation / regression-gate options, all optional and all
    /// generic: `PRACTICAL_STATE_SUMMARY` points at a previous run's
    /// state-summary.json to hand settled facts to this run instead of
    /// re-observing them; `PRACTICAL_BASELINE_FILE` supplies a
    /// pre-captured {passing, failing} test baseline (otherwise the
    /// loop captures one by running the verification commands before
    /// the first edit, unless `PRACTICAL_CAPTURE_BASELINE=0`);
    /// `PRACTICAL_ACCEPTANCE_TESTS` lists acceptance test names so
    /// completion can be judged against them plus zero new failures
    /// when pre-existing failures remain.
    /// Widened from private: used by runRepoTask too (PracticalTaskRunner+RepoTask.swift), nothing outside the module could reach either either way.
    static func loopOptions() -> (
        stateSummaryPath: String?, baselinePath: String?,
        acceptanceTests: [String], captureBaseline: Bool
    ) {
        let environment = ProcessInfo.processInfo.environment
        return (
            stateSummaryPath: environment["PRACTICAL_STATE_SUMMARY"],
            baselinePath: environment["PRACTICAL_BASELINE_FILE"],
            acceptanceTests: (environment["PRACTICAL_ACCEPTANCE_TESTS"] ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty },
            captureBaseline: environment["PRACTICAL_CAPTURE_BASELINE"] != "0"
        )
    }

    /// Widened from private: used by runRepoTask too (PracticalTaskRunner+RepoTask.swift), nothing outside the module could reach either either way.
    static func readInstruction(_ path: String) throws -> String {
        let text = try String(contentsOfFile: path, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= 16_000 else {
            throw Failure.arguments("instruction file is empty or too large")
        }
        return text
    }

    /// Widened from private: used by runRepoTask too (PracticalTaskRunner+RepoTask.swift), nothing outside the module could reach either either way.
    static func prepareEvidence(_ path: String) throws -> URL {
        let evidence = URL(fileURLWithPath: path).standardizedFileURL
        guard !FileManager.default.fileExists(atPath: evidence.path) else {
            throw Failure.arguments("evidence directory already exists: \(evidence.path)")
        }
        try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)
        return evidence
    }

    /// A GUI-style error message (e.g. PhysicalDeviceServiceError's errorDescription, which embeds the
    /// signing-preflight note -- see eval/coverage-audit-20261227/PREFLIGHT-NOTE-DISPLAY-PATH-20261228.md)
    /// when the thrown error offers one, falling back to the existing `String(describing:)` rendering
    /// otherwise (2026-12-28: PracticalTaskRunner.Failure is CustomStringConvertible, not LocalizedError,
    /// so switching unconditionally to `.localizedDescription` would have replaced its clean "device: ..."
    /// text with Foundation's generic NSError-bridged message -- this keeps every existing error's own
    /// best available text instead of picking one representation for everything).
    static func errorSummaryText(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }

    /// Widened from private: used by runRepoTask too (PracticalTaskRunner+RepoTask.swift), nothing outside the module could reach either either way.
    static func writeSummary(_ summary: [String: Any], evidence: URL) throws {
        var summary = summary
        summary["modelUsage"] = InferenceEnvironment.shared.usage
        let data = try JSONSerialization.data(
            withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: evidence.appendingPathComponent("summary.json"), options: .atomic)
        print(String(decoding: data, as: UTF8.self))
    }
}

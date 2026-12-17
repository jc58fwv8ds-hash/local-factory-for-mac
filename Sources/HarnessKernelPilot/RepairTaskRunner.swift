import Foundation
import HarnessCore
import HarnessExecution
import TaskOrchestrator

/// `--repair-task <candidate> <task.json> <model> <outputRoot> [steps=N] [edits=N]`:
/// one measured diagnosis-to-repair run. Evidence files go to a jailed work root;
/// check files go to a sibling directory the model cannot list, and the fixed
/// check argv (python3 only, {root}/{check} placeholders, never a shell) runs
/// after every edit. Final work-root files are copied to the output so grading
/// can re-run the check independently. Ground truth is never decoded here.
enum RepairTaskRunner {
    struct RepairTask: Decodable {
        let id: String
        let objective: String
        let evidenceFiles: [String: String]
        let checkFiles: [String: String]
        let checkCommand: [String]
    }
    enum Failure: Error { case arguments, scope }

    static func run(_ arguments: [String]) async throws {
        let options = Dictionary(arguments.dropFirst(6).compactMap { arg -> (String, String)? in
            let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }, uniquingKeysWith: { _, last in last })
        guard arguments.count >= 6, options.count == arguments.count - 6,
              Set(options.keys).isSubset(of: ["steps", "edits"]) else { throw Failure.arguments }
        let candidate = URL(fileURLWithPath: arguments[2]).standardizedFileURL.resolvingSymlinksInPath()
        let task = try JSONDecoder().decode(RepairTask.self,
                                            from: Data(contentsOf: URL(fileURLWithPath: arguments[3])))
        let model = arguments[4]
        guard task.id.range(of: #"^[a-z0-9-]+$"#, options: .regularExpression) != nil,
              task.checkCommand.first == "python3" else { throw Failure.scope }
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "").lowercased()
        let root = candidate.appendingPathComponent("work/repair-\(task.id)-\(stamp)")
        let checkRoot = candidate.appendingPathComponent("work/repair-\(task.id)-\(stamp)-check")
        let output = URL(fileURLWithPath: arguments[5]).appendingPathComponent("\(task.id)-\(stamp)")
        try SuiteTaskRunner.write(task.evidenceFiles, to: root)
        try SuiteTaskRunner.write(task.checkFiles, to: checkRoot)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: checkRoot)
        }

        let checkArgv = task.checkCommand.dropFirst().map {
            $0.replacingOccurrences(of: "{root}", with: root.path)
              .replacingOccurrences(of: "{check}", with: checkRoot.path)
        }
        let started = Date()
        var kpi: [String: Any] = [
            "id": task.id, "model": model,
            "startedAt": ISO8601DateFormatter().string(from: started),
        ]
        do {
            let outcome = try await RepairStage.run(
                objective: task.objective, root: root, model: model,
                maxObservations: Int(options["steps"] ?? "12") ?? 12,
                maxEdits: Int(options["edits"] ?? "4") ?? 4,
                check: { await runCheck(argv: checkArgv, cwd: root) })
            kpi["checkPassed"] = outcome.checkPassed
            kpi["summary"] = outcome.summary ?? ""
            kpi["confidence"] = outcome.confidence ?? 0
            kpi["edits"] = outcome.edits
            kpi["checkHistory"] = outcome.checkHistory
            kpi["modelCalls"] = outcome.modelCalls
            kpi["parseRepairs"] = outcome.parseRepairs
            kpi["observationCount"] = outcome.observations.count
            kpi["observations"] = outcome.observations.map {
                ["kind": $0.kind, "detail": $0.detail, "ok": $0.ok,
                 "bytes": $0.bytes, "truncated": $0.truncated]
            }
        } catch {
            kpi["runError"] = String(describing: error)
        }
        kpi["seconds"] = Date().timeIntervalSince(started)
        kpi["modelUsage"] = InferenceEnvironment.shared.usage
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        // Preserve final files for independent re-check by the grader.
        let finalDir = output.appendingPathComponent("final")
        try? FileManager.default.copyItem(at: root, to: finalDir)
        let data = try JSONSerialization.data(withJSONObject: kpi, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("kpi.json"), options: .atomic)
        print(String(decoding: data, as: UTF8.self))
    }

    static func runCheck(argv: [String], cwd: URL) async -> RepairStage.CheckResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = argv
        process.currentDirectoryURL = cwd
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": cwd.path,
                               "PYTHONDONTWRITEBYTECODE": "1"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return .init(passed: false, outputTail: "check failed to start: \(error)")
        }
        let deadline = Date().addingTimeInterval(60)
        while process.isRunning, Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if process.isRunning {
            process.terminate()
            return .init(passed: false, outputTail: "check timed out after 60s")
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(decoding: data, as: UTF8.self)
        return .init(passed: process.terminationStatus == 0,
                     outputTail: String(text.suffix(2_000)))
    }
}

import Foundation
import HarnessCore
import HarnessExecution
import TaskOrchestrator

/// `--analysis-task <candidate> <task.json> <model> <outputRoot> [live=on|off] [steps=N]`:
/// one measured run of one analysis task. Reads only what the agent may see (objective,
/// evidence files); the ground truth and reference diagnosis in the task file are never
/// decoded here — grading happens outside, after the run, from `diagnosis.json`.
/// Evidence is written to a jailed work directory; the model must observe it through
/// the read-only toolbox instead of receiving it pre-digested in the prompt.
enum AnalysisTaskRunner {
    struct AnalysisTask: Decodable {
        let id: String
        let objective: String
        let evidenceFiles: [String: String]
    }
    enum Failure: Error { case arguments, scope }

    static func run(_ arguments: [String]) async throws {
        let options = Dictionary(arguments.dropFirst(6).compactMap { arg -> (String, String)? in
            let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        }, uniquingKeysWith: { _, last in last })
        guard arguments.count >= 6, options.count == arguments.count - 6,
              Set(options.keys).isSubset(of: ["live", "steps"]),
              options["live"].map({ ["on", "off"].contains($0) }) ?? true,
              options["steps"].map({ Int($0) != nil }) ?? true else { throw Failure.arguments }
        let candidate = URL(fileURLWithPath: arguments[2]).standardizedFileURL.resolvingSymlinksInPath()
        let task = try JSONDecoder().decode(AnalysisTask.self,
                                            from: Data(contentsOf: URL(fileURLWithPath: arguments[3])))
        let model = arguments[4]
        guard task.id.range(of: #"^[a-z0-9-]+$"#, options: .regularExpression) != nil else {
            throw Failure.scope
        }
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "").lowercased()
        let root = candidate.appendingPathComponent("work/analysis-\(task.id)-\(stamp)")
        let output = URL(fileURLWithPath: arguments[5]).appendingPathComponent("\(task.id)-\(stamp)")
        try SuiteTaskRunner.write(task.evidenceFiles, to: root)

        let started = Date()
        var kpi: [String: Any] = [
            "id": task.id, "model": model,
            "startedAt": ISO8601DateFormatter().string(from: started),
            "liveCommands": options["live"] == "on",
            "maxObservations": Int(options["steps"] ?? "12") ?? 12,
        ]
        do {
            let outcome = try await AnalysisStage.run(
                objective: task.objective, root: root, model: model,
                maxObservations: Int(options["steps"] ?? "12") ?? 12,
                allowLiveCommands: options["live"] == "on")
            kpi["diagnosisSubmitted"] = outcome.diagnosis != nil
            kpi["modelCalls"] = outcome.modelCalls
            kpi["parseRepairs"] = outcome.parseRepairs
            kpi["observations"] = outcome.observations.map {
                ["kind": $0.kind, "detail": $0.detail, "ok": $0.ok,
                 "bytes": $0.bytes, "truncated": $0.truncated]
            }
            kpi["observationCount"] = outcome.observations.count
            kpi["observationTexts"] = outcome.observationTexts
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            if let diagnosis = outcome.diagnosis {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(diagnosis)
                    .write(to: output.appendingPathComponent("diagnosis.json"), options: .atomic)
            }
            try outcome.rawFinal.write(to: output.appendingPathComponent("raw-final.txt"),
                                       atomically: true, encoding: .utf8)
        } catch {
            kpi["runError"] = String(describing: error)
        }
        kpi["seconds"] = Date().timeIntervalSince(started)
        kpi["modelUsage"] = InferenceEnvironment.shared.usage
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: kpi, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("kpi.json"), options: .atomic)
        print(String(decoding: data, as: UTF8.self))
        try? FileManager.default.removeItem(at: root)
    }
}

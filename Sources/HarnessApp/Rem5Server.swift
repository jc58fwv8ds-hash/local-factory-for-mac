import Foundation
import HarnessCore

/// Starts the rem5 llama-server (`~/rem5-serve/serve.sh`, 127.0.0.1:8088) for Qwen4-35B-A3B with its image projector
/// (2026-12-06: the coding model; every call but the ones with pictures, then those too once the projector was found), and
/// stops it again. serve.sh fixes the server's settings (context, caches, projector) and is installed from the rem5 source
/// (`scripts/rem5/install.sh`), so the App passes only the model file. It and the 27B (Backburner) do not fit in memory
/// together: the coordinator stops that first; a server the user started elsewhere is never stopped, and this one is then
/// refused with a message instead (serve.sh refuses too, beside any other large model).
actor Rem5Server {
    static let shared = Rem5Server()

    enum Failure: LocalizedError {
        case notInstalled(String), modelMissing(String), otherServerBusy(String), didNotStart(String)
        var errorDescription: String? {
            switch self {
            case .notInstalled(let path): "rem5 のサーバーが見つかりません(\(path))。rem5 の scripts/rem5/install.sh で入れてください。"
            case .modelMissing(let path): "Qwen4 のモデルが見つかりません(\(path))。"
            case .otherServerBusy(let what): "\(what)が別に起動されているため、Qwen4 を動かすメモリがありません。止めてからもう一度試してください。"
            case .didNotStart(let log): "Qwen4(rem5)を起動できませんでした。記録: \(log)"
            }
        }
    }

    static let port = 8088
    private let serve = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("rem5-serve/serve.sh")
    private let health = URL(string: "http://127.0.0.1:\(Rem5Server.port)/health")!
    private var process: Process?
    private var currentModel: String?
    /// A healthy rem5 server this App did not start (a previous Factory instance, or serve.sh by hand):
    /// used as-is and never stopped by this App (2026-12-12: refusing it blocked every model call after a reinstall).
    private var adopted = false
    private var starting: Task<Void, Error>?

    var log: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Harness/rem5-server.log")
    }

    /// "rem5:<gguf>" ({home} = the home folder) -> the model file.
    static func modelPath(from identifier: String) -> String? {
        guard identifier.hasPrefix(LocalInferenceService.rem5Prefix) else { return nil }
        return String(identifier.dropFirst(LocalInferenceService.rem5Prefix.count))
            .replacingOccurrences(of: "{home}", with: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    func ensureRunning(model: String) async throws {
        // Set before anything below can change it: whether this actor already thought a server was there to begin
        // with, not whether it still is by the time start() is tried (2026-12-25, real-use test ④4a: the fix for a
        // restart that succeeds silently and says nothing at all).
        let hadServer = process != nil || adopted
        let stopReason = ProcessStopReason.of(process)
        if process?.isRunning == true, currentModel == model, await isHealthy() { return }
        if adopted, currentModel == model, await isHealthy() { return }
        if await adoptIfServingQwen4() { currentModel = model; return }
        if let starting { return try await starting.value }
        let task = Task { try await start(model: model) }
        starting = task
        defer { starting = nil }
        try await task.value
        if hadServer { await ModelRecoveryNotice.shared.record("Qwen4(rem5)", reason: stopReason) }
    }

    var isRunning: Bool { process?.isRunning == true || adopted }

    /// The server on 8088 is ours to use when it is healthy and reports the qwen4-rem5 model serve.sh registers;
    /// anything else answering there stays unknown and is refused as before.
    private func adoptIfServingQwen4() async -> Bool {
        guard await isHealthy() else { return false }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(Self.port)/v1/models")!)
        request.timeoutInterval = 2
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let text = String(data: data, encoding: .utf8),
              text.contains("qwen4-rem5") else { return false }
        adopted = true
        return true
    }

    /// Stops only the server this App started. serve.sh runs llama-server in its own process (exec), so the process this
    /// App holds is the server itself; serve.sh's swap watcher ends with it.
    func stop() {
        if adopted { adopted = false; currentModel = nil; return }
        guard let process else { return }
        let pid = process.processIdentifier
        process.terminate()
        for _ in 0..<300 where process.isRunning { usleep(100_000) }   // llama-server frees ~24 GB; allow 30 s
        if process.isRunning { kill(pid, SIGKILL) }
        self.process = nil
        currentModel = nil
    }

    private func start(model: String) async throws {
        guard FileManager.default.isExecutableFile(atPath: serve.path) else { throw Failure.notInstalled(serve.path) }
        guard FileManager.default.fileExists(atPath: model) else { throw Failure.modelMissing(model) }
        adopted = false   // the server it was used from is gone; what starts here is this App's own, to be stopped by it
        if process != nil { stop() }
        // The coordinator has just stopped this App's Backburner; give it a moment to free its port, and refuse when a
        // server started elsewhere still holds one.
        for (port, what) in [(Self.port, "ポート \(Self.port) の別のサーバー"), (8080, "27B のサーバー(Backburner)")] {
            for _ in 0..<30 where BackburnerServer.portInUse(port) { try await Task.sleep(for: .seconds(1)) }
            if BackburnerServer.portInUse(port) { throw Failure.otherServerBusy(what) }
        }
        await ImageGenerationService.releaseLanguageModels()   // Ollama's models
        BackburnerServer.raiseWiredLimitIfNeeded(for: "Qwen4(rem5)")
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Appended, not cleared (2026-12-06): when serve.sh's guard stops the server the App starts it again at once, and
        // a cleared log lost why it stopped. Started over past 64 MB, the previous one kept as .old.
        Self.rotate(log, above: 64 << 20)
        if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
        let output = try FileHandle(forWritingTo: log)
        try output.seekToEnd()
        output.write(Data("\n==== \(Date().formatted(.iso8601)) Local Factory starts the server (\(model))\n".utf8))
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/bin/bash")
        server.arguments = [serve.path, "run"]
        server.currentDirectoryURL = serve.deletingLastPathComponent()
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["MODEL"] = model
        server.environment = environment
        server.standardOutput = output
        server.standardError = output
        try server.run()
        process = server
        currentModel = model
        // Load: ~23 s with the projector on a warm SSD (2026-12-06); allow 5 minutes for a cold one.
        for _ in 0..<300 {
            // Its own process first: if it exits (serve.sh refused, or the load failed), its answers are not ours.
            guard server.isRunning else { break }
            if await isHealthy() { return }
            try await Task.sleep(for: .seconds(1))
        }
        stop()
        throw Failure.didNotStart(log.path)
    }

    static func rotate(_ log: URL, above limit: Int) {
        let size = (try? FileManager.default.attributesOfItem(atPath: log.path)[.size] as? Int) ?? 0
        guard size > limit else { return }
        let old = log.appendingPathExtension("old")
        try? FileManager.default.removeItem(at: old)
        try? FileManager.default.moveItem(at: log, to: old)
    }

    private func isHealthy() async -> Bool {
        var request = URLRequest(url: health)
        request.timeoutInterval = 2
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }
}

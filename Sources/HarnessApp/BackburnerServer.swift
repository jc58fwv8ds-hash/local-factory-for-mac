import Foundation
import HarnessCore

/// Starts the locally installed Backburner server (`~/backburner/scripts/serve.sh`, 127.0.0.1:8080) the first time its model
/// is used and stops it when the App quits, so no Terminal is needed. Raising the GPU wired-memory limit needs administrator
/// rights: only then, macOS shows its own password dialog (osascript `with administrator privileges`); the App never stores
/// or sees the password. If the dialog is cancelled the server still starts with the system default limit.
actor BackburnerServer {
    static let shared = BackburnerServer()

    enum Failure: LocalizedError {
        case notInstalled, didNotStart(String)
        var errorDescription: String? {
            switch self {
            case .notInstalled: "Backburner が見つかりません(~/backburner)。"
            case .didNotStart(let log): "Backburner を起動できませんでした。記録: \(log)"
            }
        }
    }

    private let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("backburner")
    private let health = URL(string: "http://127.0.0.1:8080/health")!
    private var process: Process?
    private var starting: Task<Void, Error>?
    /// The GGUF this App's server was started with (nil: serve.sh's default model).
    private var currentModel: String?

    /// A Backburner model identifier "gguf:<path>" names the file to serve ({home} = the home folder); any other
    /// identifier means the default model (2026-10-09: the writing model of 用途ごとのモデル runs 2.4x faster here than
    /// in Ollama, 8.1 vs 3.4 tokens/s for the same IQ3 file).
    static func modelPath(from identifier: String) -> String? {
        guard identifier.hasPrefix("gguf:") else { return nil }
        return String(identifier.dropFirst(5))
            .replacingOccurrences(of: "{home}", with: FileManager.default.homeDirectoryForCurrentUser.path)
    }

    var log: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Harness/backburner-server.log")
    }

    /// Wired-memory limit (MB) Backburner wants on this Mac, or nil when no change is needed (same rule as its launcher).
    static func wiredLimitToRequest(memoryMB: Int, currentLimitMB: Int) -> Int? {
        let want = memoryMB - 4096
        return memoryMB <= 32768 && currentLimitMB < want ? want : nil
    }

    func ensureRunning(model: String? = nil) async throws {
        let hadServer = process != nil; let wasHealthy = await isHealthy()   // unhealthy here (not from stop() below) is a crash
        if wasHealthy {
            if process != nil, model == currentModel { return }
            // A server this App did not start (one from Terminal, or one an earlier run left behind) is used as-is only
            // when it serves the model asked for (2026-11-11: reinstalled, the writer's 9B went to a leftover 27B without
            // its image encoder; every request failed with 「image input is not supported」, pictures went untranslated).
            if process == nil {
                let served = await servedModelPath()
                if served == nil || model == nil ? true : served == model { return }
                Self.stopLeftoverServer()
            } else {
                stop()
                // Stopping serve.sh leaves its llama-server holding 8180 for a while; the next start then could not bind
                // and the run stopped with 「Backburner を起動できませんでした」 (2026-11-17, switching to the second writer).
                Self.stopLeftoverServer()
            }
            for _ in 0..<30 where await isHealthy() { try await Task.sleep(for: .seconds(1)) }
            for _ in 0..<30 where Self.portInUse(8180) { try await Task.sleep(for: .seconds(1)) }
        }
        if let starting { return try await starting.value }
        let task = Task { try await start(model: model) }
        starting = task
        defer { starting = nil }
        try await task.value
        if hadServer, !wasHealthy { await ModelRecoveryNotice.shared.record("Backburner") }
    }

    /// The model file the server on 8080 serves (llama-server's /props), nil when it cannot say.
    func servedModelPath() async -> String? {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:8080/props")!)
        request.timeoutInterval = 3
        if let (data, _) = try? await URLSession.shared.data(for: request),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let path = object["model_path"] as? String {
            return path
        }
        // A fallback for an OpenAI-compatible server without llama-server's /props; the model it serves is named by its identifier.
        var models = URLRequest(url: URL(string: "http://127.0.0.1:8080/v1/models")!)
        models.timeoutInterval = 3
        guard let (data, _) = try? await URLSession.shared.data(for: models),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = object["data"] as? [[String: Any]] else { return nil }
        return list.compactMap { ($0["id"] as? String).flatMap(Self.modelPath(from:)) }.first
    }

    /// A Backburner left serving another model: its serve.sh, proxy and llama-server, and nothing else.
    static func stopLeftoverServer() {
        for pattern in ["backburner/scripts/serve.sh", "scripts/proxy.py", "backburner/llama.cpp/build-metal/bin/llama-server"] {
            _ = run("/usr/bin/pkill", ["-f", pattern], timeout: 5)
        }
    }

    /// Something still listens on the port (the llama-server behind the proxy).
    static func portInUse(_ port: Int) -> Bool {
        !run("/usr/sbin/lsof", ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"], timeout: 5).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Stops only a server this App started; a server the user launched in Terminal is left alone.
    func stop() {
        process?.terminate()
        process = nil
        currentModel = nil
    }

    /// A Backburner answers on 127.0.0.1:8080, this App's or one started in Terminal.
    func isAnswering() async -> Bool { await isHealthy() }

    private func start(model: String?) async throws {
        let serve = directory.appendingPathComponent("scripts/serve.sh")
        guard FileManager.default.isExecutableFile(atPath: serve.path) else { throw Failure.notInstalled }
        Self.raiseWiredLimitIfNeeded()
        // A llama-server whose proxy is gone still holds 8180 and answers nothing: it is a leftover, stopped before starting.
        if Self.portInUse(8180) { Self.stopLeftoverServer() }
        for _ in 0..<30 where Self.portInUse(8180) { try await Task.sleep(for: .seconds(1)) }
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/bin/bash")
        server.arguments = [serve.path]
        server.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        let venv = directory.appendingPathComponent(".venv/bin").path
        environment["PATH"] = venv + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["PY"] = venv + "/python3"
        // The 27B's image encoder (the projector of the same model, 2026-10-18): Computer Use reads window pictures with it.
        let projector = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Models/Qwen3.8-27B-mmproj.gguf")
        if model == nil, FileManager.default.fileExists(atPath: projector.path) { environment["LLAMA_ARG_MMPROJ"] = projector.path }
        // The helper Mac reads the last layers of long prompts alongside (HelperNode.prepareSplitTail); its tail is cut from
        // the default 27B, so only that model is split.
        if model == nil, let tail = await HelperNode.shared.prepareSplitTail() { environment["LLAMA_SPLIT_TAIL"] = tail }
        if let model {
            // Another GGUF than the default 27B: the DFlash drafter is trained for that 27B and slows a fine-tune down
            // (a 27B fine-tune: 8.1 tokens/s with it, 10.4 without, measured 2026-10-10), so it runs without speculation.
            environment["MODEL"] = model
            environment["DRAFT"] = ""
            environment["SPEC_TYPE"] = "none"
            // Its own image encoder when one lies beside it as <name>.mmproj.gguf (2026-11-04, the agent's 35B A3B).
            let own = URL(fileURLWithPath: model).deletingPathExtension().appendingPathExtension("mmproj.gguf")
            if FileManager.default.fileExists(atPath: own.path) { environment["LLAMA_ARG_MMPROJ"] = own.path }
        }
        server.environment = environment
        server.standardOutput = output
        server.standardError = output
        try server.run()
        process = server
        currentModel = model
        // Model load takes ~25 s on a warm SSD; allow up to 8 minutes.
        for _ in 0..<480 {
            if await isHealthy() { return }
            guard server.isRunning else { break }
            try await Task.sleep(for: .seconds(1))
        }
        stop()
        throw Failure.didNotStart(log.path)
    }

    private func isHealthy() async -> Bool {
        var request = URLRequest(url: health)
        request.timeoutInterval = 2
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    /// Also used by the other large local models (Rem5Server): the limit resets at every restart of the Mac.
    static func raiseWiredLimitIfNeeded(for name: String = "Backburner") {
        let memoryMB = Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)
        guard let current = Int(Self.run("/usr/sbin/sysctl", ["-n", "iogpu.wired_limit_mb"], timeout: 5).trimmingCharacters(in: .whitespacesAndNewlines)),
              let want = Self.wiredLimitToRequest(memoryMB: memoryMB, currentLimitMB: current) else { return }
        let script = "do shell script \"/usr/sbin/sysctl iogpu.wired_limit_mb=\(want)\" with administrator privileges "
            + "with prompt \"\(name) がモデルを GPU メモリに保持できるように設定します(再起動まで有効)。\""
        _ = Self.run("/usr/bin/osascript", ["-e", script])
    }

    /// `timeout`: quick callers (`lsof`, `pkill`, `sysctl -n`) pass a short one; `osascript … with administrator
    /// privileges` (waits for a typed password) keeps the long default. Two faults found together (2026-12-25,
    /// `aPortNobodyListensOnIsFree` hanging the whole suite): reading the pipe only after `waitUntilExit()`
    /// deadlocks once a pipe nobody drains fills up, and `lsof -i` can land in the kernel's uninterruptible wait
    /// (`ps` shows `U`), where not even `SIGKILL` reaches it — so `terminate()` is not followed by a wait for it.
    static func run(_ path: String, _ arguments: [String], timeout: TimeInterval = 300) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        let collected = LockedData()
        pipe.fileHandleForReading.readabilityHandler = { handle in collected.append(handle.availableData) }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }
        guard (try? process.run()) != nil else { return "" }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline { usleep(10_000) }
        if process.isRunning { process.terminate() }
        return String(decoding: collected.take(), as: UTF8.self)
    }
}

/// The large local models' one owner (ModelRuntimeCoordinator): the 27B on Backburner and Qwen4 on rem5 do not fit in
/// memory together, so a request holds a lease while it runs and a request for another model waits for it.
enum ModelRuntimes {
    struct Backburner: ModelRuntimeBackend {
        func start(model: String?) async throws { try await BackburnerServer.shared.ensureRunning(model: model) }
        func stop() async { await BackburnerServer.shared.stop() }
    }
    struct Rem5: ModelRuntimeBackend {
        func start(model: String?) async throws {
            guard let model else { throw Rem5Server.Failure.modelMissing("-") }
            try await Rem5Server.shared.ensureRunning(model: model)
        }
        func stop() async { await Rem5Server.shared.stop() }
    }
    static let shared = ModelRuntimeCoordinator(backends: ["backburner": Backburner(), "rem5": Rem5()])

    /// The target a Backburner-runtime request needs; nil for requests that need none (other runtimes).
    static func target(for request: InferenceRequest) -> ModelRuntimeCoordinator.Target? {
        guard request.runtime == .backburner else { return nil }
        return target(backburnerModel: request.modelIdentifier)
    }

    /// The server a Backburner-runtime model identifier needs: "rem5:<gguf>" → rem5, "gguf:<path>" or the default 27B →
    /// Backburner; nil for the helper Mac's model, which needs none here.
    static func target(backburnerModel identifier: String) -> ModelRuntimeCoordinator.Target? {
        guard !identifier.hasPrefix("helper:") else { return nil }
        if let model = Rem5Server.modelPath(from: identifier) { return .init(backend: "rem5", model: model) }
        return .init(backend: "backburner", model: BackburnerServer.modelPath(from: identifier))
    }

    static func backend(_ name: String?) -> (any ModelRuntimeBackend)? {
        switch name {
        case "backburner": Backburner()
        case "rem5": Rem5()
        default: nil
        }
    }

    /// The model file a Backburner-runtime identifier names ("gguf:" or "rem5:"), nil for the default 27B and the others.
    static func modelFile(_ identifier: String) -> String? {
        BackburnerServer.modelPath(from: identifier) ?? Rem5Server.modelPath(from: identifier)
    }
}

/// Runs each Backburner-runtime request under a lease for its model; every other runtime passes straight through.
struct BackburnerAwareInferenceProvider: ModelInferenceProvider {
    let base: any ModelInferenceProvider
    /// An error after which the server does not recover by itself.
    static func leftBroken(_ error: Error) -> Bool {
        let text = String(describing: error) + error.localizedDescription
        return ["Compute error", "GPU Timeout", "backend is in error state"].contains(where: text.contains)
    }

    func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
        let request = VisionRoute.apply(request, visionModel: PurposeModelSettings().visionModel)
        guard let target = ModelRuntimes.target(for: request) else { return await base.events(for: request) }
        await InferenceIndicator.shared.begin(.waiting)
        let lease: ModelRuntimeCoordinator.Lease
        do { lease = try await ModelRuntimes.shared.acquire(target) } catch {
            await InferenceIndicator.shared.finish()   // or the light of the work area stays on with nothing running
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
        do {
            await InferenceIndicator.shared.enter(.loading)
            // Under the lease the model stays; starting again only checks that it still answers (or restarts it after a crash).
            try await ModelRuntimes.backend(target.backend)?.start(model: target.model)
        } catch {
            await ModelRuntimes.shared.release(lease)
            await InferenceIndicator.shared.finish()
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
        await InferenceIndicator.shared.enter(.reading)
        let upstream = await base.events(for: request)
        let base = self.base
        return AsyncThrowingStream { continuation in
            let task = Task {
                var gave = false
                do {
                    for try await piece in upstream {
                        gave = true
                        await InferenceIndicator.shared.piece()
                        continuation.yield(piece)
                    }
                    continuation.finish()
                } catch where !gave && ["backburner", "rem5"].contains(target.backend) && Self.leftBroken(error) {
                    // The GPU timed out (another program used it at the same time) and llama.cpp's Metal backend stays
                    // broken until it is started again (2026-11-16: every later request answered 「Compute error.」).
                    // Started again and asked once more.
                    do {
                        let backend = ModelRuntimes.backend(target.backend)
                        await backend?.stop()
                        try await backend?.start(model: target.model)
                        for try await piece in await base.events(for: request) {
                            await InferenceIndicator.shared.piece()
                            continuation.yield(piece)
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
                await InferenceIndicator.shared.finish()
                await ModelRuntimes.shared.release(lease)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// The App's own model calls (conversation, rename, analysis, documents, images' prompt) are appended per day to
/// ~/Library/Application Support/Harness/model-calls/YYYY-MM-DD.jsonl (backlog #41); files older than 14 days are removed.
struct LoggingInferenceProvider: ModelInferenceProvider {
    let base: any ModelInferenceProvider

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Harness/model-calls", isDirectory: true)
    }

    func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
        // recorded as sent: a request with pictures for a model that cannot see them goes to the vision model
        let request = VisionRoute.apply(request, visionModel: PurposeModelSettings().visionModel)
        let upstream = await base.events(for: request)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let file = Self.folder.appendingPathComponent(formatter.string(from: Date()) + ".jsonl")
        let started = Date()
        return AsyncThrowingStream { continuation in
            let task = Task {
                var text = ""
                do {
                    for try await piece in upstream { text += piece; continuation.yield(piece) }
                    ModelCallLog.record(request, response: text, error: nil, seconds: Date().timeIntervalSince(started), to: file)
                    continuation.finish()
                } catch {
                    ModelCallLog.record(request, response: text.isEmpty ? nil : text, error: error,
                                        seconds: Date().timeIntervalSince(started), to: file)
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

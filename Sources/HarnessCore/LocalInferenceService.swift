import Foundation

public actor LocalInferenceService: ModelInferenceProvider {
    public init() {}

    public func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let urlRequest = try Self.makeURLRequest(for: request)
                    for try await piece in Self.events(sending: urlRequest, runtime: request.runtime) {
                        continuation.yield(piece)
                    }
                    continuation.finish()
                } catch InferenceError.reasoningExhaustedBudget {
                    // One generic, transparent retry (2026-12-28, see InferenceError.reasoningExhaustedBudget's
                    // own comment): this error only fires when attempt 1 yielded zero content to the caller
                    // (the whole output budget went to the model's own reasoning channel), so nothing needs to
                    // be rolled back here -- the retry's stream is simply forwarded in its place. Disabling
                    // thinking entirely frees the full budget for the actual answer. Applies to any caller
                    // (chat, the orchestrated code-edit run, the CLI) with no caller-side change needed.
                    do {
                        let retryRequest = try Self.makeURLRequest(for: request, disableThinking: true)
                        for try await piece in Self.events(sending: retryRequest, runtime: request.runtime) {
                            continuation.yield(piece)
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    /// Every request goes out on a connection of its own (2026-12-23). With one session for all, a request made while another
    /// was still answered waited for that one's connection, and llama-server closes it in the same millisecond in which the
    /// answer ends: the waiting request was put on a closed connection and lost (-1005, a POST is not sent again), which ended
    /// a whole AUTOPILOT run with 「サーバーを起動してください」 while the server was well. The server itself takes them in order.
    static func events(sending urlRequest: URLRequest, runtime: RuntimeKind) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let session = LocalInferenceSessionPolicy.session()
                defer { session.invalidateAndCancel() }
                do {
                    let (bytes, response) = try await session.bytes(for: urlRequest)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw InferenceError.invalidResponse
                    }
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        throw InferenceError.serverError(
                            statusCode: httpResponse.statusCode,
                            message: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode)
                        )
                    }

                    var receivedContent = false
                    var receivedReasoning = false
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        let content = try Self.content(from: line, runtime: runtime)
                        if let content, !content.isEmpty {
                            receivedContent = true
                            continuation.yield(content)
                        } else if (runtime == .lmStudio || runtime == .backburner), InferenceStreamParser.openAICarriesReasoning(line) {
                            receivedReasoning = true
                        }
                    }

                    try Task.checkCancellation()
                    guard receivedContent else {
                        throw receivedReasoning ? InferenceError.reasoningExhaustedBudget : InferenceError.emptyResponse
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch let error as InferenceError {
                    continuation.finish(throwing: error)
                } catch let error as URLError {
                    continuation.finish(
                        throwing: InferenceError.connectionFailed(
                            runtime,
                            error.localizedDescription
                        )
                    )
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    private static func content(from line: String, runtime: RuntimeKind) throws -> String? {
        switch runtime {
        case .ollama:
            try InferenceStreamParser.ollamaContent(from: line)
        case .lmStudio, .backburner:
            try InferenceStreamParser.openAIContent(from: line)
        case .harness:
            throw InferenceError.unsupportedRuntime(.harness)
        }
    }

    public static let backburnerChatURL = "http://127.0.0.1:8080/v1/chat/completions"
    /// Qwen4-35B-A3B with its image projector on the rem5 llama-server (2026-12-06), started by the App in place of the 27B:
    /// model identifiers "rem5:<gguf>". Its grammar decoder keeps response_format, so the schema stays out of the prompt.
    public static let rem5ChatURL = "http://127.0.0.1:8088/v1/chat/completions"
    public static let rem5Prefix = "rem5:"

    private static func makeURLRequest(for request: InferenceRequest, disableThinking: Bool = false) throws -> URLRequest {
        let resolved: URL
        let body = try InferencePayloadEncoder.body(for: request, disableThinking: disableThinking)

        switch request.runtime {
        case .ollama:
            resolved = URL(string: "http://127.0.0.1:11434/api/chat")!
        case .lmStudio:
            // LM Studio by default; another local OpenAI-compatible server (e.g. llama-server) via the environment.
            resolved = ProcessInfo.processInfo.environment["HARNESS_OPENAI_COMPATIBLE_URL"].flatMap(URL.init(string:))
                ?? URL(string: "http://127.0.0.1:1234/v1/chat/completions")!
        case .backburner:
            resolved = URL(string: request.modelIdentifier.hasPrefix(Self.rem5Prefix) ? Self.rem5ChatURL : Self.backburnerChatURL)!
        case .harness:
            throw InferenceError.unsupportedRuntime(.harness)
        }
        // OpenSky boundary (2026-12-15): whichever route picked the endpoint — the environment override included —
        // it must stay on this Mac, or nothing is sent.
        let url = try LocalModelEndpoint.validated(resolved)

        var urlRequest = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData
        )
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 600
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = body
        return urlRequest
    }
}

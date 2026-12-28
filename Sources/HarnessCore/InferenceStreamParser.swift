import Foundation

public enum InferenceStreamParser {
    public static func ollamaContent(from line: String) throws -> String? {
        guard !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = line.data(using: .utf8) else { return nil }
        let envelope = try JSONDecoder().decode(OllamaEnvelope.self, from: data)
        if let error = envelope.error, !error.isEmpty {
            throw InferenceError.serverError(statusCode: 200, message: error)
        }
        return envelope.message?.content
    }

    public static func openAIContent(from line: String) throws -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", !payload.isEmpty,
              let data = payload.data(using: .utf8) else { return nil }

        let envelope = try JSONDecoder().decode(OpenAIEnvelope.self, from: data)
        if let error = envelope.error?.message, !error.isEmpty {
            throw InferenceError.serverError(statusCode: 200, message: error)
        }
        return envelope.choices?.first?.delta.content
    }

    /// True when this SSE line carries reasoning-channel text (`delta.reasoning_content`), distinct from the
    /// visible `delta.content` that `openAIContent` reads -- 2026-12-28: confirmed via a direct diagnostic call
    /// to the live rem5 server that Qwen4's reasoning template (`reasoning_effort` in `chat_template_kwargs`)
    /// streams its whole chain-of-thought on this separate field while `content` stays nil, so a complex prompt
    /// can exhaust the entire `maximumOutputTokens` budget on reasoning alone (`finish_reason:"length"`) with
    /// zero visible content ever produced -- previously indistinguishable from a genuinely broken/empty reply.
    /// Decoding errors here are swallowed (returns false): the caller already decodes the same line for content
    /// and will surface a real parse failure from that call.
    public static func openAICarriesReasoning(_ line: String) -> Bool {
        guard line.hasPrefix("data:") else { return false }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard payload != "[DONE]", !payload.isEmpty, let data = payload.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(OpenAIReasoningEnvelope.self, from: data) else { return false }
        return envelope.choices?.first?.delta.reasoningContent?.isEmpty == false
    }
}

private struct OllamaEnvelope: Decodable {
    struct Message: Decodable {
        let content: String?
    }

    let message: Message?
    let error: String?
}

private struct OpenAIEnvelope: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
        }

        let delta: Delta
    }

    struct ErrorBody: Decodable {
        let message: String
    }

    let choices: [Choice]?
    let error: ErrorBody?
}

private struct OpenAIReasoningEnvelope: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let reasoningContent: String?
            enum CodingKeys: String, CodingKey { case reasoningContent = "reasoning_content" }
        }

        let delta: Delta
    }

    let choices: [Choice]?
}

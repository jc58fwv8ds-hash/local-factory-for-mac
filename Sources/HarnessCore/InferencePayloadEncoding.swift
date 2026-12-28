import Foundation

public enum InferencePayloadEncoder {
    /// `schemaInPrompt`: see the OpenAI-compatible case.
    public static func body(for request: InferenceRequest,
                            schemaInPrompt: Bool = ProcessInfo.processInfo.environment["HARNESS_OPENAI_SCHEMA_IN_PROMPT"] == "1",
                            disableThinking: Bool = false) throws -> Data {
        guard VisualAttachmentPolicy.validationError(
            for: request.images.map(\.descriptor)
        ) == nil else {
            throw InferenceError.invalidVisualAttachments
        }
        let schema = request.structuredOutput.map(InferenceJSONSchema.init)
        let temperature = request.temperature ?? (request.structuredOutput == nil ? 0.25 : 0)
        switch request.runtime {
        case .ollama:
            return try encoded(
                OllamaInferencePayload(
                    model: request.modelIdentifier,
                    messages: ollamaMessages(for: request),
                    stream: true,
                    think: false,
                    format: schema.map { _ in SchemaPlace() },
                    options: OllamaOptions(
                        numPredict: request.maximumOutputTokens,
                        temperature: temperature,
                        numCtx: request.minimumContextTokens
                    )
                ),
                schema: schema
            )
        case .lmStudio, .backburner:
            // A server without a grammar decoder validates a response_format reply before sending any of it: nothing
            // streams, so the first-token watchdog cut off 4 of 30 tasks, and 4 more ended on its "did not return valid
            // JSON". With HARNESS_OPENAI_SCHEMA_IN_PROMPT=1 the schema goes into the prompt instead.
            let schemaInPrompt = schema != nil && schemaInPrompt && request.runtime == .lmStudio
            return try encoded(
                OpenAIInferencePayload(
                    model: request.modelIdentifier,
                    messages: openAIMessages(for: request, schemaInstruction: schemaInPrompt ? try schema.map(schemaInstruction) : nil),
                    temperature: temperature,
                    stream: true,
                    maxTokens: request.maximumOutputTokens,
                    responseFormat: schemaInPrompt || schema == nil ? nil : OpenAIResponseFormat(),
                    chatTemplateKwargs: disableThinking ? .thinkingDisabled : .reasoningLow
                ),
                schema: schema
            )
        case .harness:
            throw InferenceError.unsupportedRuntime(.harness)
        }
    }

    /// The payload with the schema at its place, its fields in the declared order.
    private static func encoded(_ payload: some Encodable, schema: InferenceJSONSchema?) throws -> Data {
        var body = try JSONEncoder().encode(payload)
        if let schema, let place = body.range(of: Data("\"\(SchemaPlace.mark)\"".utf8)) {
            body.replaceSubrange(place, with: Data(try InferenceSchemaText.text(of: schema.schema).utf8))
        }
        return body
    }

    private static func ollamaMessages(for request: InferenceRequest) -> [OllamaMessage] {
        let target = lastUserMessageIndex(in: request.messages)
        return request.messages.enumerated().map { index, message in
            OllamaMessage(
                role: message.role,
                content: message.content,
                images: index == target
                    ? request.images.map { $0.data.base64EncodedString() }
                    : nil
            )
        }
    }

    static func schemaInstruction(_ schema: InferenceJSONSchema) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let text = String(decoding: try encoder.encode(schema), as: UTF8.self)
        return "\n\nReply with exactly one JSON object that matches this JSON Schema, and nothing else (no code fence, "
            + "no text before or after it):\n" + text
    }

    private static func openAIMessages(for request: InferenceRequest, schemaInstruction: String? = nil) -> [OpenAIMessage] {
        let target = lastUserMessageIndex(in: request.messages)
        return request.messages.enumerated().map { index, message in
            let message = index == target && schemaInstruction != nil
                ? InferenceMessage(role: message.role, content: message.content + schemaInstruction!) : message
            guard index == target, !request.images.isEmpty else {
                return OpenAIMessage(role: message.role, content: .text(message.content))
            }
            let images = request.images.map {
                "data:\($0.descriptor.format.mimeType);base64,\($0.data.base64EncodedString())"
            }
            return OpenAIMessage(
                role: message.role,
                content: .multimodal(text: message.content, imageDataURLs: images)
            )
        }
    }

    private static func lastUserMessageIndex(in messages: [InferenceMessage]) -> Int? {
        messages.indices.last { messages[$0].role == .user }
    }
}

/// Stands in a payload where the schema goes.
private struct SchemaPlace: Encodable {
    static let mark = "schema-" + UUID().uuidString

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.mark)
    }
}

private struct OllamaInferencePayload: Encodable {
    let model: String
    let messages: [OllamaMessage]
    let stream: Bool
    let think: Bool
    let format: SchemaPlace?
    let options: OllamaOptions
}

private struct OllamaMessage: Encodable {
    let role: InferenceMessage.Role
    let content: String
    let images: [String]?
}

private struct OllamaOptions: Encodable {
    let numPredict: Int
    let temperature: Double
    let numCtx: Int?

    enum CodingKeys: String, CodingKey {
        case numPredict = "num_predict"
        case temperature
        case numCtx = "num_ctx"
    }
}

private struct OpenAIInferencePayload: Encodable {
    let model: String
    let messages: [OpenAIMessage]
    let temperature: Double
    let stream: Bool
    let maxTokens: Int
    let responseFormat: OpenAIResponseFormat?
    let chatTemplateKwargs: ChatTemplateKwargs

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature, stream
        case maxTokens = "max_tokens"
        case responseFormat = "response_format"
        case chatTemplateKwargs = "chat_template_kwargs"
    }
}

/// llama-server chat templates (e.g. Qwen, Glimmer) otherwise emit reasoning first, which can consume a whole
/// small output budget (the pre/post-task health probe's 64 tokens) before any `content` appears. `reasoning_effort`
/// is read by both Qwen's and Glimmer's templates and reduces (does not fully silence) reasoning on each.
/// **Do not also send `enable_thinking`**: confirmed live 2026-12-27 that Qwen4's own template raises a hard
/// Jinja exception ("Conflicting thinking settings: enable_thinking=false with reasoning_effort=low") when both
/// are present together, which the server turns into an HTTP 500 — every real Qwen4 request failed this way from
/// the `reasoning_effort` field being added (2026-12-26) until this fix, including the realistic17 production
/// batch (all 10 tasks: `ENVIRONMENT_INVALID`/`noGeneration`, since the server never returns a body to read from).
/// `enable_thinking: false` alone fully silences Qwen4's reasoning (0 chars); `reasoning_effort: "low"` alone
/// only reduces it (confirmed ~44-276 chars on short/medium prompts, well within health-probe and task budgets,
/// but 2026-12-28: a large/complex real-project prompt can push reasoning past the whole output budget even at
/// "low" -- confirmed live against the rem5 server, `finish_reason:"length"` with zero `content` ever streamed.
/// `LocalInferenceService` retries exactly once with `.thinkingDisabled` when that specific failure is detected,
/// rather than changing this default for every call -- the default stays the measured, accepted trade-off above).
private struct ChatTemplateKwargs: Encodable {
    let reasoningEffort: String?
    let enableThinking: Bool?

    enum CodingKeys: String, CodingKey {
        case reasoningEffort = "reasoning_effort"
        case enableThinking = "enable_thinking"
    }

    static let reasoningLow = ChatTemplateKwargs(reasoningEffort: "low", enableThinking: nil)
    /// 2026-12-28: used only by LocalInferenceService's one-time retry after a confirmed reasoning-budget
    /// exhaustion -- never sent alongside `reasoning_effort` (the Jinja conflict above).
    static let thinkingDisabled = ChatTemplateKwargs(reasoningEffort: nil, enableThinking: false)
}

private struct OpenAIMessage: Encodable {
    let role: InferenceMessage.Role
    let content: OpenAIMessageContent
}

private enum OpenAIMessageContent: Encodable {
    case text(String)
    case multimodal(text: String, imageDataURLs: [String])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let text):
            try container.encode(text)
        case .multimodal(let text, let urls):
            try container.encode(
                [OpenAIContentPart.text(text)] + urls.map(OpenAIContentPart.image)
            )
        }
    }
}

private struct OpenAIContentPart: Encodable {
    struct ImageURL: Encodable { let url: String }
    let type: String
    let text: String?
    let imageURL: ImageURL?

    static func text(_ text: String) -> OpenAIContentPart {
        OpenAIContentPart(type: "text", text: text, imageURL: nil)
    }

    static func image(_ url: String) -> OpenAIContentPart {
        OpenAIContentPart(type: "image_url", text: nil, imageURL: ImageURL(url: url))
    }

    enum CodingKeys: String, CodingKey {
        case type, text
        case imageURL = "image_url"
    }
}

private struct OpenAIResponseFormat: Encodable {
    let type = "json_schema"
    let jsonSchema = JSONSchemaBody()

    enum CodingKeys: String, CodingKey {
        case type
        case jsonSchema = "json_schema"
    }

    struct JSONSchemaBody: Encodable {
        let name = "harness_response"
        let strict = true
        let schema = SchemaPlace()
    }
}

import Foundation

public struct InferenceMessage: Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case system
        case user
        case assistant
    }

    public let role: Role
    public let content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}

public struct InferenceImage: Equatable, Sendable {
    public let descriptor: VisualAttachmentDescriptor
    public let data: Data
    public let recognizedText: VisualTextTranscript?

    public init?(
        descriptor: VisualAttachmentDescriptor,
        data: Data,
        recognizedText: VisualTextTranscript? = nil
    ) {
        guard descriptor.byteCount == data.count,
              descriptor.contentHash == VisualContentHash.sha256Hex(of: data),
              VisualAttachmentPolicy.validationError(for: descriptor) == nil else {
            return nil
        }
        self.descriptor = descriptor
        self.data = data
        self.recognizedText = recognizedText?.attachmentID == descriptor.id
            ? recognizedText
            : nil
    }
}

public struct InferenceRequest: Equatable, Sendable {
    public let runtime: RuntimeKind
    public let modelIdentifier: String
    public let messages: [InferenceMessage]
    public let maximumOutputTokens: Int
    public let structuredOutput: InferenceStructuredOutput?
    public let images: [InferenceImage]
    /// Minimum runtime context window. nil keeps the runtime default (app behaviour
    /// unchanged); Ollama otherwise silently truncates prompts beyond its default.
    public let minimumContextTokens: Int?
    /// Sampling temperature; nil keeps the defaults (0 for structured output, 0.25 for conversation).
    public let temperature: Double?

    public init(
        runtime: RuntimeKind,
        modelIdentifier: String,
        messages: [InferenceMessage],
        maximumOutputTokens: Int = InferenceOutputBudget.conversation,
        structuredOutput: InferenceStructuredOutput? = nil,
        images: [InferenceImage] = [],
        minimumContextTokens: Int? = nil,
        temperature: Double? = nil
    ) {
        self.runtime = runtime
        self.modelIdentifier = modelIdentifier
        self.messages = messages
        self.maximumOutputTokens = InferenceOutputBudget.bounded(maximumOutputTokens)
        self.structuredOutput = structuredOutput
        self.images = images
        self.minimumContextTokens = minimumContextTokens
        self.temperature = temperature
    }
}

public enum InferenceError: LocalizedError, Equatable, Sendable {
    case unsupportedRuntime(RuntimeKind)
    case invalidResponse
    case serverError(statusCode: Int, message: String)
    case connectionFailed(RuntimeKind, String)
    case emptyResponse
    /// 2026-12-28 (realistic5件実制作1件目、見た目はemptyResponseと区別できなかった反復停止の原因調査):
    /// an OpenAI-compatible reasoning template (Qwen4 with `reasoning_effort`) streamed its whole chain-of-
    /// thought on the separate `reasoning_content` delta field and hit `maximumOutputTokens` before `content`
    /// ever got a single token -- confirmed by a direct diagnostic call to the live rem5 server
    /// (finish_reason:"length", zero content, reasoning_content present on every chunk). Indistinguishable from
    /// `.emptyResponse` to a caller reading only `content`, but the cause and the fix differ: this is a
    /// thinking-budget exhaustion, not a broken/empty server reply, so `LocalInferenceService` retries once with
    /// thinking fully disabled instead of surfacing this to the caller at all (see its own comment).
    case reasoningExhaustedBudget
    case repeatedResponse
    case unchangedRephrase
    case responseSentenceCount(expected: Int, actual: Int)
    case invalidVisualAttachments
    /// A model endpoint outside this Mac (OpenSky boundary, 2026-12-15): refused before anything is sent.
    case nonLocalEndpoint(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedRuntime(let runtime):
            "\(runtime.rawValue)はまだ推論に対応していません。"
        case .invalidResponse:
            "AIランタイムから認識できない応答が返されました。"
        case .serverError(let statusCode, let message):
            "AIランタイムがエラーを返しました（\(statusCode)）：\(message)"
        // Its server is the App's own and is started by the next request (2026-12-24: 「Backburnerへ接続できませんでした。サーバーを起動して
        // ください。」 was said when the rem5 server had stopped).
        case .connectionFailed(.backburner, let detail):
            "モデルとの接続が途中で切れました(\(detail))。もう一度送ると、モデルを起動し直してから答えます。"
        case .connectionFailed(let runtime, let detail):
            "\(runtime.rawValue)へ接続できませんでした。サーバーを起動してください。\(detail)"
        case .emptyResponse:
            "AIモデルから本文を受け取れませんでした。"
        case .reasoningExhaustedBudget:
            "AIモデルが考える処理だけで出力上限に達し、本文が出ませんでした(考える処理を減らして再試行します)。"
        case .repeatedResponse:
            "考え直しても前と同じ返答だったため、新しい提案として保存していません。次に具体化したい点をひとつ教えてね。"
        case .unchangedRephrase:
            "言い直しを1回試しましたが、前と同じ文章だったため保存していません。変えたい言葉や雰囲気をもう少し教えてね。"
        case .responseSentenceCount(let expected, let actual):
            "AIが指定の\(expected)文にまとめられず、\(actual)文のままだったため、この返答は保存していません。もう一度頼んでね。"
        case .invalidVisualAttachments:
            "画像の数・容量・形式を確認できないため、AIへ送りませんでした。"
        case .nonLocalEndpoint(let endpoint):
            "モデル接続先「\(endpoint)」はこのMacの中ではないため、送信しませんでした。接続先は 127.0.0.1 / localhost / ::1 だけに固定されています。"
        }
    }
}

public protocol ModelInferenceProvider: Sendable {
    func events(for request: InferenceRequest) async -> AsyncThrowingStream<String, Error>
}

import Foundation

public struct ModelCatalogEntry: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let summary: String
    public let parameterLabel: String
    public let estimatedSizeGB: Double
    public let isRecommended: Bool
    public let ollamaIdentifier: String
    public let lmStudioIdentifier: String
    /// The Backburner-runtime identifier (e.g. "rem5:<gguf>"), for entries that are a local file rather than something
    /// downloaded through Ollama/LM Studio. Nil for the acquisition-catalog entries above.
    public let backburnerIdentifier: String?
    public let matchingTokens: [String]
    public let capabilities: Set<VisualModelCapability>

    public init(
        id: String,
        displayName: String,
        summary: String,
        parameterLabel: String,
        estimatedSizeGB: Double,
        isRecommended: Bool,
        ollamaIdentifier: String,
        lmStudioIdentifier: String,
        backburnerIdentifier: String? = nil,
        matchingTokens: [String] = [],
        capabilities: Set<VisualModelCapability> = [.textConversation]
    ) {
        self.id = id
        self.displayName = displayName
        self.summary = summary
        self.parameterLabel = parameterLabel
        self.estimatedSizeGB = estimatedSizeGB
        self.isRecommended = isRecommended
        self.ollamaIdentifier = ollamaIdentifier
        self.lmStudioIdentifier = lmStudioIdentifier
        self.backburnerIdentifier = backburnerIdentifier
        self.matchingTokens = matchingTokens
        self.capabilities = capabilities
    }

    public func identifier(for runtime: RuntimeKind) -> String? {
        switch runtime {
        case .harness: nil
        case .ollama: ollamaIdentifier
        case .lmStudio: lmStudioIdentifier
        case .backburner: backburnerIdentifier
        }
    }
}

public extension ModelCatalogEntry {
    static let recommended: [ModelCatalogEntry] = [
        ModelCatalogEntry(
            id: "qwen-3.8-27b-q4",
            displayName: "Qwen 3.8 27B",
            summary: "最新世代で設計・実装・検証を長く回す本命候補",
            parameterLabel: "27B ・ Q4_K_M",
            estimatedSizeGB: 16.8,
            isRecommended: true,
            ollamaIdentifier: "hf.co/lmstudio-community/Qwen3.8-27B-GGUF:Q4_K_M",
            lmStudioIdentifier: "https://huggingface.co/lmstudio-community/Qwen3.8-27B-GGUF@Q4_K_M",
            matchingTokens: ["qwen3.8", "27b", "q4"],
            capabilities: [.textConversation, .imageUnderstanding]
        ),
        ModelCatalogEntry(
            id: "qwen-3.5-9b-q4",
            displayName: "Qwen 3.5 9B",
            summary: "軽い修正や要約を素早く行う省メモリモデル",
            parameterLabel: "9B ・ Q4_K_M",
            estimatedSizeGB: 6.6,
            isRecommended: false,
            ollamaIdentifier: "qwen3.5:9b-q4_K_M",
            lmStudioIdentifier: "qwen/qwen3.5-9b@q4_k_m",
            matchingTokens: ["qwen3.5", "9b", "q4"]
        )
    ]

    /// Qwen4 35B A3B on rem5 (2026-12-06 フェーズ2): the current main coding/evaluation model, run locally through
    /// Backburner's rem5 backend (127.0.0.1:8088). It is not something the app downloads through Ollama/LM Studio, so it
    /// is kept out of `recommended` (the acquisition catalog `ModelManagerView`/`ModelAcquisitionChecks` use) and offered
    /// separately to evaluation paths that want the current main model (see `EvaluationModelTarget` in HarnessCoreChecks).
    static let rem5Qwen4 = ModelCatalogEntry(
        id: "qwen4-35b-rem5",
        displayName: "Qwen4 35B A3B(rem5)",
        summary: "rem5で動かすコーディング・評価の主力モデル(画像も読める)",
        parameterLabel: "35B A3B(活性3B) ・ Q4_K_M",
        estimatedSizeGB: 23.4,
        isRecommended: true,
        ollamaIdentifier: "",
        lmStudioIdentifier: "",
        backburnerIdentifier: "rem5:{home}/Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf",
        matchingTokens: ["qwen4", "35b", "rem5"],
        capabilities: [.textConversation, .imageUnderstanding]
    )
}

public enum VisualModelCapabilityResolver {
    public static func capabilities(for model: ModelSelection) -> Set<VisualModelCapability> {
        if let capabilities = model.capabilities { return capabilities }
        let identifier = model.identifier.lowercased()
        return ModelCatalogEntry.recommended.first { entry in
            !entry.matchingTokens.isEmpty
                && entry.matchingTokens.allSatisfy { identifier.contains($0.lowercased()) }
        }?.capabilities ?? [.textConversation]
    }
}

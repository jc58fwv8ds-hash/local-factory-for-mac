import Foundation
import HarnessCore
import Observation

// MARK: - Production Card Kind

/// The kind of production card displayed on the iPhone.
enum ProductionCardKind: String, Codable, Sendable, Equatable, Hashable {
    case imageGeneration
    case videoGeneration
    case fileChangeDiff
    case plan
}

// MARK: - Production Card Status

/// Lifecycle status of a production card.
enum ProductionCardStatus: String, Codable, Sendable, Equatable, Hashable {
    case pending
    case inProgress
    case completed
    case failed
}

// MARK: - Production Card Payloads

/// Payload for image generation cards.
struct ProductionImagePayload: Codable, Sendable, Equatable, Hashable {
    let prompt: String
    let generatedImageBase64: String?
    let modelID: String?
}

/// Payload for video generation cards.
struct ProductionVideoPayload: Codable, Sendable, Equatable, Hashable {
    let prompt: String
    let videoURL: String?
    let durationSeconds: Double?
    let modelID: String?
}

/// Payload for file-change diff cards.
struct ProductionDiffPayload: Codable, Sendable, Equatable, Hashable {
    let filePath: String
    let diffText: String
    let additions: Int
    let deletions: Int
}

/// Payload for plan cards.
struct ProductionPlanPayload: Codable, Sendable, Equatable, Hashable {
    let title: String
    let steps: [String]
}

// MARK: - Production Card

/// A single production card representing an image/video generation, file diff, or plan.
struct ProductionCard: Codable, Sendable, Equatable, Hashable, Identifiable {
    let id: String
    let kind: ProductionCardKind
    let title: String
    let status: ProductionCardStatus
    let createdAt: Date
    let updatedAt: Date
    let imagePayload: ProductionImagePayload?
    let videoPayload: ProductionVideoPayload?
    let diffPayload: ProductionDiffPayload?
    let planPayload: ProductionPlanPayload?
}

// MARK: - Decoding from AgentWireEvent

extension ProductionCard {

    /// Builds a `ProductionCard` from a `ProductionResult` received over AgentWire.
    init(productionResult: ProductionResult) {
        let now = Date()
        self.id = UUID().uuidString
        self.createdAt = now
        self.updatedAt = now
        self.title = Self.title(for: productionResult)
        self.status = productionResult.success ? .completed : .failed

        switch productionResult.commandKind {
        case .imageGeneration:
            self.kind = .imageGeneration
            self.imagePayload = ProductionImagePayload(
                prompt: "",
                generatedImageBase64: productionResult.base64Image,
                modelID: nil
            )
            self.videoPayload = nil
            self.diffPayload = nil
            self.planPayload = nil

        case .videoGeneration:
            self.kind = .videoGeneration
            self.imagePayload = nil
            self.videoPayload = ProductionVideoPayload(
                prompt: "",
                videoURL: productionResult.base64Video,
                durationSeconds: nil,
                modelID: nil
            )
            self.diffPayload = nil
            self.planPayload = nil

        case .fileChange:
            self.kind = .fileChangeDiff
            self.imagePayload = nil
            self.videoPayload = nil
            self.diffPayload = ProductionDiffPayload(
                filePath: productionResult.filePath ?? "",
                diffText: productionResult.diff ?? "",
                additions: productionResult.additions ?? 0,
                deletions: productionResult.deletions ?? 0
            )
            self.planPayload = nil

        case .artifactPlan:
            self.kind = .plan
            self.imagePayload = nil
            self.videoPayload = nil
            self.diffPayload = nil
            self.planPayload = ProductionPlanPayload(
                title: productionResult.planTitle ?? "",
                steps: productionResult.planSteps ?? []
            )
        }
    }

    /// Builds a `ProductionCard` from a `ProductionCommand` (initial pending state).
    init(productionCommand: ProductionCommand) {
        let now = Date()
        self.id = UUID().uuidString
        self.createdAt = now
        self.updatedAt = now
        self.status = .pending
        self.title = Self.title(for: productionCommand)

        switch productionCommand.kind {
        case .imageGeneration:
            self.kind = .imageGeneration
            self.imagePayload = ProductionImagePayload(
                prompt: productionCommand.prompt,
                generatedImageBase64: nil,
                modelID: nil
            )
            self.videoPayload = nil
            self.diffPayload = nil
            self.planPayload = nil

        case .videoGeneration:
            self.kind = .videoGeneration
            self.imagePayload = nil
            self.videoPayload = ProductionVideoPayload(
                prompt: productionCommand.prompt,
                videoURL: nil,
                durationSeconds: nil,
                modelID: nil
            )
            self.diffPayload = nil
            self.planPayload = nil

        case .fileChange:
            self.kind = .fileChangeDiff
            self.imagePayload = nil
            self.videoPayload = nil
            self.diffPayload = ProductionDiffPayload(
                filePath: "",
                diffText: "",
                additions: 0,
                deletions: 0
            )
            self.planPayload = nil

        case .artifactPlan:
            self.kind = .plan
            self.imagePayload = nil
            self.videoPayload = nil
            self.diffPayload = nil
            self.planPayload = ProductionPlanPayload(
                title: productionCommand.prompt,
                steps: []
            )
        }
    }

    /// Derives a display title from a production command.
    private static func title(for command: ProductionCommand) -> String {
        switch command.kind {
        case .imageGeneration: "画像生成"
        case .videoGeneration: "動画生成"
        case .fileChange: "ファイル変更"
        case .artifactPlan: "計画"
        }
    }

    /// Derives a display title from a production result.
    private static func title(for result: ProductionResult) -> String {
        switch result.commandKind {
        case .imageGeneration: "画像生成"
        case .videoGeneration: "動画生成"
        case .fileChange: result.filePath ?? "ファイル変更"
        case .artifactPlan: result.planTitle ?? "計画"
        }
    }
}

// MARK: - AgentRemoteLink Production Card Handling

extension AgentRemoteLink {

    /// All production cards received and stored, keyed by card ID.
    @ObservationIgnored
    private static var cardStorage: [String: ProductionCard] = [:]

    /// Returns all production cards sorted by most recently updated first.
    @MainActor
    static func allCards() -> [ProductionCard] {
        cardStorage.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Returns the card with the given ID, if present.
    @MainActor
    static func card(id: String) -> ProductionCard? {
        cardStorage[id]
    }

    /// Stores or replaces a production card.
    @MainActor
    static func store(_ card: ProductionCard) {
        cardStorage[card.id] = card
    }

    /// Removes a production card by ID.
    @MainActor
    static func removeCard(id: String) {
        cardStorage.removeValue(forKey: id)
    }

    /// Clears all stored production cards.
    @MainActor
    static func clearAllCards() {
        cardStorage.removeAll()
    }

    /// Handles a `ProductionResult` event: creates or updates a card and saves it to the store.
    @MainActor
    func handleProductionResult(_ result: ProductionResult) {
        let card = ProductionCard(productionResult: result)
        Self.store(card)
        agent.saveProductionCard(card)
    }

    /// Handles a `ProductionProgress` event: updates the status of the matching card.
    @MainActor
    func handleProductionProgress(_ progress: ProductionProgress) {
        let matching = Self.allCards().first {
            $0.kind.matchesCommandKind(progress.commandKind)
                && $0.status == .pending
        }
        guard let existing = matching else { return }
        let updated = ProductionCard(
            id: existing.id,
            kind: existing.kind,
            title: existing.title,
            status: Self.status(from: progress.status),
            createdAt: existing.createdAt,
            updatedAt: Date(),
            imagePayload: existing.imagePayload,
            videoPayload: existing.videoPayload,
            diffPayload: existing.diffPayload,
            planPayload: existing.planPayload
        )
        Self.store(updated)
        agent.saveProductionCard(updated)
    }

    /// Handles a `ProductionCommand` event: creates a pending card and saves it.
    @MainActor
    func handleProductionCommand(_ command: ProductionCommand) {
        let card = ProductionCard(productionCommand: command)
        Self.store(card)
        agent.saveProductionCard(card)
    }

    /// Maps a progress status string to a `ProductionCardStatus`.
    private static func status(from raw: String) -> ProductionCardStatus {
        switch raw.lowercased() {
        case "completed", "done", "finished": .completed
        case "failed", "error": .failed
        case "pending", "queued": .pending
        default: .inProgress
        }
    }
}

// MARK: - ProductionCardKind ↔ ProductionCommandKind Mapping

extension ProductionCardKind {

    /// Returns `true` when this card kind corresponds to the given command kind.
    func matchesCommandKind(_ commandKind: ProductionCommandKind) -> Bool {
        switch (self, commandKind) {
        case (.imageGeneration, .imageGeneration),
             (.videoGeneration, .videoGeneration),
             (.fileChangeDiff, .fileChange),
             (.plan, .artifactPlan):
            return true
        default:
            return false
        }
    }
}

// MARK: - AgentStore Production Card Persistence

extension AgentStore {

    private static let productionCardsKey = "productionCards"

    /// Saves a production card to persistent storage.
    @MainActor
    func saveProductionCard(_ card: ProductionCard) {
        var cards = loadProductionCards()
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            cards[index] = card
        } else {
            cards.append(card)
        }
        persistProductionCards(cards)
    }

    /// Loads all persisted production cards.
    @MainActor
    func loadProductionCards() -> [ProductionCard] {
        guard let data = UserDefaults.standard.data(
            forKey: "\(Self.productionCardsKey).\(self.selectedProjectPath ?? "default")"
        ) else { return [] }
        return (try? JSONDecoder().decode([ProductionCard].self, from: data)) ?? []
    }

    /// Removes a production card by ID from persistent storage.
    @MainActor
    func removeProductionCard(id: String) {
        var cards = loadProductionCards()
        cards.removeAll { $0.id == id }
        persistProductionCards(cards)
    }

    /// Removes all production cards from persistent storage.
    @MainActor
    func removeAllProductionCards() {
        persistProductionCards([])
    }

    @MainActor
    private func persistProductionCards(_ cards: [ProductionCard]) {
        let key = "\(Self.productionCardsKey).\(self.selectedProjectPath ?? "default")"
        if let data = try? JSONEncoder().encode(cards) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

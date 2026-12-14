import ApplicationServices
import Foundation
import HarnessCore
import HarnessWire
import Observation
import UniformTypeIdentifiers

/// The agent screen (2026-11-02): requests typed on the Mac or sent from a paired device run Computer Use on this Mac
/// (apps through the accessibility API, Safari, and web search on this Mac's own RustXNG). One request runs at a time;
/// an action that cannot be undone waits for approval from the Mac or the device. The conversation is kept on disk.
@MainActor
@Observable
final class AgentStore {
    static let shared = AgentStore()

    struct Approval: Equatable {
        let id: UUID
        let action: String
        let reason: String
    }

    var entries: [AgentEntry] = []
    var draft = ""
    var pendingApproval: Approval?
    var isRunning = false
    /// The project picker's list (2026-12-14, AgentWire.Command .projectList/.projectListResponse/.projectSelect;
    /// see ProjectListTests).
    var projectList: [ProjectSummary] = []
    var activeProject: ProjectSummary?
    /// The 制作 tab's cards (2026-12-14) — backed by the same persisted store `saveProductionCard`/
    /// `loadProductionCards` already write to.
    var productionCards: [ProductionCard] { loadProductionCards() }
    var attachments: [AttachmentInfo] = []
    var approvalQueue: [ApprovalRequest] = []
    var artifactCards: [ArtifactCard] = []
    /// When the running request began, for the remaining time here and on the iPhone.
    var startedAt: Date?
    var searchInstalled = LocalWebSearch.isInstalled

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored var selectedProjectPath: String?
    @ObservationIgnored private var approvalContinuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var listeners: [UUID: (AgentEntry) -> Void] = [:]
    @ObservationIgnored private var approvalQueueContinuations: [UUID: CheckedContinuation<Bool, Never>] = [:]
    @ObservationIgnored let controller = AccessibilityComputerUse()
    @ObservationIgnored let journal = ComputerUseJournal.standard
    @ObservationIgnored let provider: any ModelInferenceProvider =
        LoggingInferenceProvider(base: BackburnerAwareInferenceProvider(base: LocalInferenceService()))
    @ObservationIgnored let model = AgentStore.agentModel
    @ObservationIgnored var wireLink: (any AgentWireLink)?

    /// The agent reads a screen or search results every step, so how fast a model reads matters more than how well it
    /// writes (2026-11-04: the 27B read 75-90 tokens a second, 12-18 s a step). rem5's Qwen4 (2026-12-06, the current
    /// main model; it already reads screenshots via its projector) when it is installed, else Qwen 3.6 35B A3B (3B
    /// active), else the 27B; loaded by itself like every Backburner model.
    static var agentModel: ModelSelection {
        let rem5 = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Models/qwen4-35b-a3b-uncensored/Qwen4-35B-A3B-Uncensored-AD-Q4_K_M.gguf")
        if FileManager.default.fileExists(atPath: rem5.path) {
            return ModelSelection(
                identifier: "rem5:" + rem5.path,
                displayName: "Qwen4 35B A3B(rem5)",
                runtime: .backburner,
                capabilities: [.textConversation, .imageUnderstanding]
            )
        }
        let fast = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Models/Qwen3.6-35B-A3B-UD-IQ4_XS.gguf")
        // The projector is fetched after the model, so its presence also says the model file is complete.
        let projector = fast.deletingPathExtension().appendingPathExtension("mmproj.gguf")
        if FileManager.default.fileExists(atPath: fast.path), FileManager.default.fileExists(atPath: projector.path) {
            return ModelSelection(identifier: "gguf:" + fast.path, displayName: "Qwen 3.6 35B A3B", runtime: .backburner)
        }
        return ModelSelection(identifier: "qwen3.8-27b-iq4xs", displayName: "Backburner", runtime: .backburner)
    }
    @ObservationIgnored let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/LocalFactory/Agent/conversation.json")

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([AgentEntry].self, from: data) {
            entries = saved
        }
    }

    var hasAccessibilityPermission: Bool { AXIsProcessTrusted() }

    /// Codex's Submission queue: every front end sends its ops here.
    @discardableResult
    func handle(_ op: AgentOp) -> String {
        switch op {
        case .request(let text, let source):
            let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !request.isEmpty else { return "依頼が空です" }
            guard !isRunning else { return "いまは別の依頼を実行中です。終わってから送ってください" }
            start(request, source: source)
            return "受け付けました"
        case .approve(let id, let allowed):
            guard pendingApproval?.id == id else { return "この確認はもう終わっています" }
            answerApproval(allowed)
            return allowed ? "実行します" : "止めました"
        case .interrupt:
            task?.cancel()
            answerApproval(false)
            return "止めました"
        }
    }

    func send() {
        handle(.request(draft, .mac))
        draft = ""
    }

    /// Codex's Event queue: a device listening to the conversation (the remote link) gets every new entry.
    func listen(_ listener: @escaping (AgentEntry) -> Void) -> UUID {
        let id = UUID(); listeners[id] = listener; return id
    }

    func stopListening(_ id: UUID) { listeners[id] = nil }

    // MARK: - Phase 2: Project List

    func selectProject(id: String) {
        selectedProjectPath = id
    }

    /// AgentWire.Command .projectSelect: switches `activeProject` to the matching entry in `projectList`, or
    /// leaves it unchanged if `command.projectID` doesn't match anything (see ProjectListTests).
    func applyProjectSelect(_ command: AgentWire.Command) {
        guard let idString = command.projectID, let id = UUID(uuidString: idString) else { return }
        guard let match = projectList.first(where: { $0.id == id }) else { return }
        activeProject = match
    }

    // MARK: - Phase 2: Attachment Store

    func saveAttachment(data: Data, filename: String, mimeType: String) -> AttachmentInfo {
        let id = UUID()
        let ext = (filename as NSString).pathExtension
        let storedName = ext.isEmpty ? id.uuidString : "\(id.uuidString).\(ext)"
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalFactory/Attachments")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent(storedName)
        try? data.write(to: path)
        let info = AttachmentInfo(id: id, filename: filename, path: path.path, mimeType: mimeType, size: data.count, receivedAt: Date())
        attachments.append(info)
        return info
    }

    func removeAttachment(id: UUID) {
        if let info = attachments.first(where: { $0.id == id }) {
            try? FileManager.default.removeItem(atPath: info.path)
        }
        attachments.removeAll { $0.id == id }
    }

    // MARK: - Phase 2: Approval Queue

    var pendingApprovals: [ApprovalRequest] {
        approvalQueue.filter { $0.state == .pending }
    }

    func enqueueApproval(action: String, reason: String, agentKind: AgentKind) -> ApprovalRequest {
        let request = ApprovalRequest(id: UUID(), action: action, reason: reason, agentKind: agentKind, state: .pending, createdAt: Date())
        approvalQueue.append(request)
        return request
    }

    func resolveApproval(id: UUID, allowed: Bool) {
        guard let index = approvalQueue.firstIndex(where: { $0.id == id }) else { return }
        approvalQueue[index].state = allowed ? .approved : .denied
        if let continuation = approvalQueueContinuations.removeValue(forKey: id) {
            continuation.resume(returning: allowed)
        }
    }

    func awaitApproval(id: UUID) async -> Bool {
        await withCheckedContinuation { continuation in
            approvalQueueContinuations[id] = continuation
        }
    }

    // MARK: - Phase 2: Artifact Card Store

    func addArtifactCard(_ card: ArtifactCard) {
        artifactCards.append(card)
    }

    func artifactCards(of kind: ArtifactCardKind) -> [ArtifactCard] {
        artifactCards.filter { $0.kind == kind }
    }

    func removeArtifactCard(id: UUID) {
        artifactCards.removeAll { $0.id == id }
    }

    func clear() {
        guard !isRunning else { return }
        entries = []
        save()
    }

    private func start(_ request: String, source: AgentSource) {
        let goal = AgentGoal.compose(request: request, entries: entries)
        append(AgentEntry(kind: .request, text: request, detail: goal, source: source))
        isRunning = true
        startedAt = Date()
        let controller = self.controller, journal = self.journal, provider = self.provider, model = self.model
        let search: (@Sendable (String) async throws -> String)? = LocalWebSearch.isInstalled ? { @Sendable query in try await LocalWebSearch().search(query) } : nil
        task = Task { [weak self] in
            weak let store = self
            let result = await ComputerUseAgent.run(
                goal: goal, controller: controller,
                decide: { messages, screenshot in
                    var reply = ""
                    let request = InferenceRequest(runtime: model.runtime, modelIdentifier: model.identifier, messages: messages,
                                                   maximumOutputTokens: 1_200,
                                                   images: await ComputerUseScreenshot.inferenceImages(screenshot), temperature: 0)
                    for try await piece in await provider.events(for: request) { reply += piece }
                    return reply
                },
                approve: { action, reason in
                    let allowed = await store?.askApproval(action: action, reason: reason) ?? false
                    journal.record(goal: goal, approval: (action, reason, allowed))
                    return allowed
                },
                onStep: { step in
                    journal.record(goal: goal, step: step)
                    await store?.append(AgentEntry(kind: .step, text: step.action, detail: step.result))
                },
                search: search)
            journal.record(goal: goal, outcome: "\(result)")
            self?.finish(result)
        }
    }

    private func askApproval(action: String, reason: String) async -> Bool {
        let approval = Approval(id: UUID(), action: action, reason: reason)
        append(AgentEntry(id: approval.id, kind: .approval, text: action, detail: reason))
        return await withCheckedContinuation { continuation in
            approvalContinuation = continuation
            pendingApproval = approval
        }
    }

    private func answerApproval(_ allowed: Bool) {
        pendingApproval = nil
        approvalContinuation?.resume(returning: allowed)
        approvalContinuation = nil
    }

    /// When the running request should be done, going by earlier ones.
    var expectedEnd: Date? {
        guard isRunning, let startedAt, let expected = JobTimeEstimates().expected("agent") else { return nil }
        return startedAt.addingTimeInterval(expected)
    }

    private func finish(_ result: ComputerUseOutcome) {
        isRunning = false
        if case .done = result, let startedAt { JobTimeEstimates().record("agent", seconds: Date().timeIntervalSince(startedAt)) }
        startedAt = nil
        task = nil
        switch result {
        case .done(let summary): append(AgentEntry(kind: .outcome, text: "完了しました: \(summary)"))
        case .needsUser(let message):
            // The question stays in `detail`: the next request is taken as its answer (AgentGoal.compose).
            append(AgentEntry(kind: .outcome, text: "あなたの判断が必要です: \(message)", detail: message))
        case .stopped(let message): append(AgentEntry(kind: .outcome, text: "止めました: \(message)"))
        case .stepLimit:
            append(AgentEntry(kind: .outcome, text: "\(ComputerUseAgent.maximumSteps) 手で終わらなかったので止めました。依頼を細かくして頼み直してください。"))
        }
    }

    private func append(_ entry: AgentEntry) {
        entries.append(entry)
        if entries.count > 400 { entries.removeFirst(entries.count - 400) }
        for listener in listeners.values { listener(entry) }
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: file, options: .atomic) }
    }
}

// MARK: - Phase 2 Types

struct ProjectInfo: Codable, Sendable, Identifiable {
    var id: String { path }
    let name: String
    let path: String
    let lastModified: Date
}

struct AttachmentInfo: Codable, Sendable, Identifiable {
    let id: UUID
    let filename: String
    let path: String
    let mimeType: String
    let size: Int
    let receivedAt: Date
}

enum AgentKind: String, Codable, Sendable {
    case computerUse
    case production
    case conversation
}

struct ApprovalRequest: Codable, Sendable, Identifiable {
    let id: UUID
    let action: String
    let reason: String
    let agentKind: AgentKind
    var state: ApprovalState
    let createdAt: Date
}

enum ApprovalState: String, Codable, Sendable {
    case pending
    case approved
    case denied
}

enum ArtifactCardKind: String, Codable, Sendable {
    case imageGeneration
    case videoGeneration
    case fileDiff
    case plan
}

struct ArtifactCard: Codable, Sendable, Identifiable {
    let id: UUID
    let kind: ArtifactCardKind
    let title: String
    let detail: String
    let filePath: String?
    let createdAt: Date
}


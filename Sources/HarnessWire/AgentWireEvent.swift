import Foundation

// MARK: - AgentWireEvent

/// Event types exchanged over the AgentWire protocol between Mac and iPhone.
///
/// Extends the original event set with:
/// - `.attachment` — image, document, or audio attachments (Base64-encoded).
/// - `.projectList` / `.projectSelected` — project browsing and selection.
/// - `.modelConfig` / `.modelChanged` — per-purpose model listing and change notification.
/// - `.approval` — generalized approval for any agent type (approve / reject / request revision).
///
/// Backward compatibility: the original `.approval` case (with only `approvalID`, `title`, `description`,
/// `options`, `status`) is preserved; the new fields (`agentType`) are optional with defaults.
public enum AgentWireEvent: Codable, Sendable, Equatable {

    // MARK: Original events (backward-compatible)

    case history(entries: [AgentWireEntry])
    case entry(entries: [AgentWireEntry])
    case receipt(text: String)
    case state(snapshot: AgentWireStateSnapshot)

    // MARK: (1) Attachment

    /// An attachment sent from iPhone to Mac (image, document, or audio).
    case attachment(
        attachmentID: String,
        mimeType: String,
        data: String,
        metadata: AgentWireAttachmentMetadata
    )

    // MARK: (2) Project list / selection

    /// The Mac sends its project list to the iPhone.
    case projectList(projects: [AgentWireProject])

    /// The iPhone selected a project; the Mac acknowledges.
    case projectSelected(projectID: String, name: String, path: String)

    // MARK: (3) Model config / changed

    /// Per-purpose model listing.
    case modelConfig(models: [AgentWireModelEntry])

    /// A model was changed for a given purpose.
    case modelChanged(entry: AgentWireModelEntry)

    // MARK: (4) Approval (generalized)

    /// An approval request for any agent type.
    ///
    /// Backward-compatible: `agentType` defaults to `"agent"` when absent from the wire format.
    case approval(
        agentType: String,
        approvalID: String,
        title: String,
        description: String,
        options: [AgentWireApprovalOption],
        status: AgentWireApprovalStatus
    )
}

// MARK: - AgentWireEntry

/// A single entry in the agent conversation log.
public struct AgentWireEntry: Codable, Sendable, Equatable {
    public let id: String
    public let role: String
    public let text: String
    public let timestamp: Date

    public init(id: String, role: String, text: String, timestamp: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
    }
}

// MARK: - AgentWireStateSnapshot

/// A snapshot of the agent's current state sent to the iPhone.
public struct AgentWireStateSnapshot: Codable, Sendable, Equatable {
    public let isGenerating: Bool
    public let currentPhase: String?
    public let lastEntryID: String?

    public init(
        isGenerating: Bool,
        currentPhase: String? = nil,
        lastEntryID: String? = nil
    ) {
        self.isGenerating = isGenerating
        self.currentPhase = currentPhase
        self.lastEntryID = lastEntryID
    }
}

// MARK: - AgentWireAttachmentMetadata

/// Metadata accompanying an attachment (file name and size in bytes).
public struct AgentWireAttachmentMetadata: Codable, Sendable, Equatable {
    public let fileName: String
    public let fileSizeBytes: Int

    public init(fileName: String, fileSizeBytes: Int) {
        self.fileName = fileName
        self.fileSizeBytes = fileSizeBytes
    }
}

// MARK: - AgentWireProject

/// A project entry in the project list.
public struct AgentWireProject: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let path: String

    public init(id: String, name: String, path: String) {
        self.id = id
        self.name = name
        self.path = path
    }
}

// MARK: - AgentWireModelEntry

/// A model assigned to a specific usage purpose.
public struct AgentWireModelEntry: Codable, Sendable, Equatable {
    public let purpose: String
    public let modelID: String
    public let modelName: String

    public init(purpose: String, modelID: String, modelName: String) {
        self.purpose = purpose
        self.modelID = modelID
        self.modelName = modelName
    }
}

// MARK: - AgentWireApprovalOption

/// An option presented to the user in an approval flow.
public enum AgentWireApprovalOption: String, Codable, Sendable, Equatable, CaseIterable {
    case approve
    case reject
    case requestRevision
}

// MARK: - AgentWireApprovalStatus

/// The current status of an approval request.
public enum AgentWireApprovalStatus: String, Codable, Sendable, Equatable {
    case pending
    case approved
    case rejected
    case revisionRequested
}

// MARK: - AgentWireApprovalEvent (convenience wrapper)

/// A Codable wrapper for the `.approval` event, useful for serialization and deserialization
/// with backward-compatible decoding of the original (pre-phase-2) format.
public struct AgentWireApprovalEvent: Codable, Sendable, Equatable {
    public var agentType: String
    public let approvalID: String
    public let title: String
    public let description: String
    public let options: [AgentWireApprovalOption]
    public var status: AgentWireApprovalStatus

    public init(
        agentType: String = "agent",
        approvalID: String,
        title: String,
        description: String,
        options: [AgentWireApprovalOption] = AgentWireApprovalOption.allCases,
        status: AgentWireApprovalStatus = .pending
    ) {
        self.agentType = agentType
        self.approvalID = approvalID
        self.title = title
        self.description = description
        self.options = options
        self.status = status
    }

    // Backward-compatible decoding: `agentType` was not present in phase-1 payloads.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        agentType = try container.decodeIfPresent(String.self, forKey: .agentType) ?? "agent"
        approvalID = try container.decode(String.self, forKey: .approvalID)
        title = try container.decode(String.self, forKey: .title)
        description = try container.decode(String.self, forKey: .description)
        options = try container.decodeIfPresent([AgentWireApprovalOption].self, forKey: .options)
            ?? AgentWireApprovalOption.allCases
        status = try container.decodeIfPresent(AgentWireApprovalStatus.self, forKey: .status) ?? .pending
    }

    enum CodingKeys: String, CodingKey {
        case agentType
        case approvalID
        case title
        case description
        case options
        case status
    }

    /// Converts to the `AgentWireEvent.approval` enum case.
    public var toEvent: AgentWireEvent {
        .approval(
            agentType: agentType,
            approvalID: approvalID,
            title: title,
            description: description,
            options: options,
            status: status
        )
    }
}

// MARK: - Mock Data (for testing)

public enum AgentWireEventMock {

    /// A sample history event with two entries.
    public static var history: AgentWireEvent {
        .history(entries: [
            AgentWireEntry(id: "e1", role: "user", text: "こんにちは", timestamp: Date(timeIntervalSince1970: 1_700_000_000)),
            AgentWireEntry(id: "e2", role: "assistant", text: "こんにちは！", timestamp: Date(timeIntervalSince1970: 1_700_000_001))
        ])
    }

    /// A sample single entry event.
    public static var entry: AgentWireEvent {
        .entry(entries: [
            AgentWireEntry(id: "e3", role: "user", text: "テスト", timestamp: Date(timeIntervalSince1970: 1_700_000_002))
        ])
    }

    /// A sample receipt event.
    public static var receipt: AgentWireEvent {
        .receipt(text: "了解しました")
    }

    /// A sample state snapshot event.
    public static var state: AgentWireEvent {
        .state(snapshot: AgentWireStateSnapshot(isGenerating: true, currentPhase: "thinking", lastEntryID: "e2"))
    }

    /// A sample attachment event (image).
    public static var attachment: AgentWireEvent {
        .attachment(
            attachmentID: "att-001",
            mimeType: "image/png",
            data: "iVBORw0KGgoAAAANSUhEUg==",
            metadata: AgentWireAttachmentMetadata(fileName: "screenshot.png", fileSizeBytes: 24_576)
        )
    }

    /// A sample attachment event (document).
    public static var documentAttachment: AgentWireEvent {
        .attachment(
            attachmentID: "att-002",
            mimeType: "application/pdf",
            data: "JVBERi0wLjcgMyAwIG9iag==",
            metadata: AgentWireAttachmentMetadata(fileName: "report.pdf", fileSizeBytes: 102_400)
        )
    }

    /// A sample attachment event (audio).
    public static var audioAttachment: AgentWireEvent {
        .attachment(
            attachmentID: "att-003",
            mimeType: "audio/wav",
            data: "UklGRo==",
            metadata: AgentWireAttachmentMetadata(fileName: "voice-memo.wav", fileSizeBytes: 512_000)
        )
    }

    /// A sample project list event.
    public static var projectList: AgentWireEvent {
        .projectList(projects: [
            AgentWireProject(id: "proj-1", name: "Local Factory", path: "/Users/dev/LocalFactory"),
            AgentWireProject(id: "proj-2", name: "HarnessRemote", path: "/Users/dev/HarnessRemote"),
            AgentWireProject(id: "proj-3", name: "Docs", path: "/Users/dev/Docs")
        ])
    }

    /// A sample project selected event.
    public static var projectSelected: AgentWireEvent {
        .projectSelected(projectID: "proj-1", name: "Local Factory", path: "/Users/dev/LocalFactory")
    }

    /// A sample model config event.
    public static var modelConfig: AgentWireEvent {
        .modelConfig(models: [
            AgentWireModelEntry(purpose: "chat", modelID: "qwen3-27b", modelName: "Qwen3 27B"),
            AgentWireModelEntry(purpose: "vision", modelID: "qwen3-vl-7b", modelName: "Qwen3 VL 7B"),
            AgentWireModelEntry(purpose: "tts", modelID: "qwen3-tts", modelName: "Qwen3 TTS"),
            AgentWireModelEntry(purpose: "computerUse", modelID: "qwen3-27b", modelName: "Qwen3 27B")
        ])
    }

    /// A sample model changed event.
    public static var modelChanged: AgentWireEvent {
        .modelChanged(entry: AgentWireModelEntry(purpose: "chat", modelID: "qwen3-32b", modelName: "Qwen3 32B"))
    }

    /// A sample approval event (generalized, with agentType).
    public static var approval: AgentWireEvent {
        .approval(
            agentType: "computerUse",
            approvalID: "apr-001",
            title: "ファイル変更の承認",
            description: "Sources/HarnessApp/AgentRemoteConnection.swift を変更します。",
            options: [.approve, .reject, .requestRevision],
            status: .pending
        )
    }

    /// A sample approval event (backward-compatible, agent type defaults to "agent").
    public static var legacyApproval: AgentWireEvent {
        .approval(
            agentType: "agent",
            approvalID: "apr-002",
            title: "実行の承認",
            description: "シェルコマンドを実行します。",
            options: [.approve, .reject],
            status: .pending
        )
    }

    /// A sample approval event with revision requested status.
    public static var approvalWithRevision: AgentWireEvent {
        .approval(
            agentType: "fileChange",
            approvalID: "apr-003",
            title: "差分レビュー",
            description: "3ファイルの変更があります。",
            options: [.approve, .reject, .requestRevision],
            status: .revisionRequested
        )
    }

    /// All mock events as an array, for round-trip Codable testing.
    public static var allEvents: [AgentWireEvent] {
        [
            history, entry, receipt, state,
            attachment, documentAttachment, audioAttachment,
            projectList, projectSelected,
            modelConfig, modelChanged,
            approval, legacyApproval, approvalWithRevision
        ]
    }
}

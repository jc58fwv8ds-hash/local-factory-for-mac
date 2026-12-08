import Foundation

public enum ConversationRole: String, Codable, Sendable {
    case user
    case assistant
}

public enum ConversationOrigin: String, Codable, Sendable {
    case user
    case remoteUser
    case localModel
    case externalReview
}

public struct ConversationMessage: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var role: ConversationRole
    public var content: String
    public var modelName: String?
    public var origin: ConversationOrigin
    public var visualAttachments: [VisualAttachmentDescriptor]

    public init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        role: ConversationRole,
        content: String,
        modelName: String? = nil,
        origin: ConversationOrigin? = nil,
        visualAttachments: [VisualAttachmentDescriptor] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.role = role
        self.content = content
        self.modelName = modelName
        self.origin = origin ?? (role == .user ? .user : .localModel)
        self.visualAttachments = visualAttachments
    }
}

extension ConversationMessage {
    private enum CodingKeys: String, CodingKey {
        case id
        case createdAt
        case role
        case content
        case modelName
        case origin
        case visualAttachments
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let role = try container.decode(ConversationRole.self, forKey: .role)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            role: role,
            content: try container.decode(String.self, forKey: .content),
            modelName: try container.decodeIfPresent(String.self, forKey: .modelName),
            origin: try container.decodeIfPresent(
                ConversationOrigin.self,
                forKey: .origin
            ) ?? (role == .user ? .user : .localModel),
            visualAttachments: try container.decodeIfPresent(
                [VisualAttachmentDescriptor].self,
                forKey: .visualAttachments
            ) ?? []
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(role, forKey: .role)
        try container.encode(content, forKey: .content)
        try container.encodeIfPresent(modelName, forKey: .modelName)
        try container.encode(origin, forKey: .origin)
        if !visualAttachments.isEmpty {
            try container.encode(visualAttachments, forKey: .visualAttachments)
        }
    }
}

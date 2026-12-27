import Foundation

public struct Note: Sendable, Identifiable {
    public let id: UUID
    public var text: String
    public let createdAt: Date
    public var isPinned: Bool

    public init(text: String, createdAt: Date = Date(), isPinned: Bool = false) {
        self.id = UUID()
        self.text = text
        self.createdAt = createdAt
        self.isPinned = isPinned
    }
}

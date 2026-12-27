public struct Viewer: Sendable {
    public let id: String
    public let hasParentalConsent: Bool
    public init(id: String, hasParentalConsent: Bool) {
        self.id = id
        self.hasParentalConsent = hasParentalConsent
    }
}

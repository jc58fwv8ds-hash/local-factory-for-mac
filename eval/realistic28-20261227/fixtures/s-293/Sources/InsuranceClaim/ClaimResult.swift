public enum ClaimResult: Sendable, Equatable {
    case approved
    case rejected(reason: String)
}

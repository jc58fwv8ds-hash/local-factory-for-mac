public enum ApprovalResult: Sendable, Equatable {
    case accepted
    case declined(reason: String)
}

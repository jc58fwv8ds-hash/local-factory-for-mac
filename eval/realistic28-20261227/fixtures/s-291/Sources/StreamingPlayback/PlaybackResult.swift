public enum PlaybackResult: Sendable, Equatable {
    case allowed
    case denied(reason: String)
}

public enum PlaybackVerdict: Sendable, Equatable {
    case approved
    case rejected(reason: String)
}

public enum PlaybackValidator {
    // BUG: never checks parental consent at all -- always approves.
    public static func validate(viewer: Viewer, content: Content) -> PlaybackVerdict {
        .approved
    }
}

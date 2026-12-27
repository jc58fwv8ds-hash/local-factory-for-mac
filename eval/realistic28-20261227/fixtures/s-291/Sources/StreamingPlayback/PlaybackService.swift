public enum PlaybackService {
    // BUG: never consults PlaybackValidator at all -- always allows.
    public static func play(viewer: Viewer, content: Content) -> PlaybackResult {
        .allowed
    }
}

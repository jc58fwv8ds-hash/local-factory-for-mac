import Foundation

/// How many times a generation that ended before any usable answer is tried again, the same way whatever the reason was
/// (a dropped connection, an answer with no body, a timeout): a special case per error kind would only catch the ones
/// already seen and miss the next (2026-12-26, Eden B: a stop before any body arrived — emptyResponse — never retried
/// on its own). A failure whose reason repeats unchanged is not retried further, since asking again would only return
/// the same answer; trying stops there instead of spinning for the rest of the attempts.
public enum GenerationRetryPolicy {
    /// 1 first try + 2 retries.
    public static let maximumAttempts = 3

    /// Whether the attempt that just ended (1-based) should be followed by another one.
    public static func shouldRetry(attempt: Int, reason: String, previousReason: String?) -> Bool {
        attempt < maximumAttempts && reason != previousReason
    }
}

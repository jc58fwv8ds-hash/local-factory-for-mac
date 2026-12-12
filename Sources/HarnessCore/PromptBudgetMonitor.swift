import Foundation

/// A long run (複数サイクル) piles up history, source citations and tool output in the prompt until it nears the
/// model's own context window; before item 7 there was nothing watching for that — only the history/citation
/// selection's own count and character caps (2026-12-10監督側確認). This does not truncate or fail anything by
/// itself: it only remembers the latest time a call crossed the warning line, so a caller that can reach the
/// user (WorkspaceStore, which already shows `project.activity`) can surface it once instead of the run being cut
/// off silently.
public enum PromptBudgetMonitor {
    /// The model's context window measured for this app's main runtime is ≈49K tokens (2026-12-10 handover). The
    /// warning line is 80% of it: enough run-time left to finish the current turn and wrap up deliberately instead
    /// of hitting the hard limit mid-answer.
    public static let contextWindowTokens = 49_000
    public static let warningThresholdTokens = contextWindowTokens * 4 / 5

    public struct Warning: Sendable, Equatable {
        public let tokens: Int
        public let breakdown: PromptTokenEstimate.Breakdown
        public let at: Date

        public init(tokens: Int, breakdown: PromptTokenEstimate.Breakdown, at: Date) {
            self.tokens = tokens
            self.breakdown = breakdown
            self.at = at
        }
    }

    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var stored: Warning?
        /// Bumped on every crossing, so a caller can tell a fresh one (worth telling the user again) from one it
        /// already surfaced.
        var generation = 0
    }

    private static let storage = Storage()

    /// Records this call's total against the budget; returns the warning (and a generation number) only when the
    /// threshold is crossed, so callers do not need to poll.
    @discardableResult
    public static func note(tokens: Int, breakdown: PromptTokenEstimate.Breakdown) -> (warning: Warning, generation: Int)? {
        guard tokens >= warningThresholdTokens else { return nil }
        let warning = Warning(tokens: tokens, breakdown: breakdown, at: Date())
        return storage.lock.withLock {
            storage.stored = warning
            storage.generation += 1
            return (warning, storage.generation)
        }
    }

    public static var latest: (warning: Warning, generation: Int)? {
        storage.lock.withLock { storage.stored.map { ($0, storage.generation) } }
    }
}

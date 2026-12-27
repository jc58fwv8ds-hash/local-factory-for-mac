/// Tracks one score entry per player.
public final class Leaderboard {
    private var scores: [String: Int] = [:]
    public private(set) var submissionCount: Int = 0

    public init() {}

    /// BUG: always overwrites with the new score, even if lower than a previous submission.
    public func addScore(player: String, score: Int) {
        submissionCount += 1
        scores[player] = score
    }

    public func topScore(for player: String) -> Int? {
        scores[player]
    }
}

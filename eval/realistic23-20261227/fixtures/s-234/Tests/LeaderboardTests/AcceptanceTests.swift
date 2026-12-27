import Testing
@testable import Leaderboard

struct AcceptanceTests {
    @Test func topScoreNeverDecreasesWhenALowerScoreIsSubmittedLater() {
        let board = Leaderboard()
        board.addScore(player: "alice", score: 100)
        board.addScore(player: "alice", score: 50)
        #expect(board.topScore(for: "alice") == 100)
    }

    @Test func submissionCountCountsEveryCallEvenIfTheScoreDidNotImprove() {
        let board = Leaderboard()
        board.addScore(player: "alice", score: 100)
        board.addScore(player: "alice", score: 50) // does not beat the record
        board.addScore(player: "alice", score: 10) // does not beat the record
        #expect(board.submissionCount == 3)
    }
}

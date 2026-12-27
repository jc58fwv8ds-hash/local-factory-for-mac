import Testing
@testable import Leaderboard

struct HoldoutTests {
    @Test func topScoreIsNilForAPlayerWithNoSubmissions() {
        #expect(Leaderboard().topScore(for: "nobody") == nil)
    }

    @Test func aHigherLaterScoreDoesUpdateTheTop() {
        let board = Leaderboard()
        board.addScore(player: "alice", score: 50)
        board.addScore(player: "alice", score: 100)
        #expect(board.topScore(for: "alice") == 100)
    }

    @Test func differentPlayersAreTrackedIndependently() {
        let board = Leaderboard()
        board.addScore(player: "alice", score: 100)
        board.addScore(player: "bob", score: 5)
        #expect(board.topScore(for: "alice") == 100)
        #expect(board.topScore(for: "bob") == 5)
    }

    @Test func submissionCountIsGlobalAcrossAllPlayers() {
        let board = Leaderboard()
        board.addScore(player: "alice", score: 100)
        board.addScore(player: "bob", score: 5)
        board.addScore(player: "alice", score: 1)
        #expect(board.submissionCount == 3)
    }
}

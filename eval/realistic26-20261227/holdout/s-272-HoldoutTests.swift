import Testing
@testable import HelpDeskQueue

struct HoldoutTests {
    @Test func closingAnUnassignedDeskWithAWaiterDoesNothingAndKeepsThemWaiting() {
        var service = HelpDeskService(board: DeskBoard(), backlog: EscalationBacklog())
        service.requestEscalation(deskID: "D1", agent: Agent(id: "bob"), priority: .urgent)
        service.closeTicket(deskID: "D1")
        #expect(service.board.assignedAgent(for: "D1") == nil)
        #expect(service.backlog.waitCount(for: "D1") == 1)
    }

    @Test func urgentWaitersAreServedBeforeNormalOnesAcrossSuccessiveCloses() {
        var service = HelpDeskService(
            board: DeskBoard(assignment: ["D1": Agent(id: "alice")]), backlog: EscalationBacklog())
        service.requestEscalation(deskID: "D1", agent: Agent(id: "carol"), priority: .normal)
        service.requestEscalation(deskID: "D1", agent: Agent(id: "dave"), priority: .urgent)
        service.requestEscalation(deskID: "D1", agent: Agent(id: "erin"), priority: .urgent)
        service.closeTicket(deskID: "D1")
        #expect(service.board.assignedAgent(for: "D1") == Agent(id: "dave"))
        service.closeTicket(deskID: "D1")
        #expect(service.board.assignedAgent(for: "D1") == Agent(id: "erin"))
        service.closeTicket(deskID: "D1")
        #expect(service.board.assignedAgent(for: "D1") == Agent(id: "carol"))
        #expect(service.backlog.waitCount(for: "D1") == 0)
    }

    @Test func statusWithNoWaitersOmitsTheWaitingSuffix() {
        let board = DeskBoard(assignment: ["D1": Agent(id: "alice")])
        #expect(board.status(for: "D1", backlog: EscalationBacklog()) == "対応中（alice）")
    }

    @Test func deskSummaryActiveCountIsUnaffectedByTheFix() {
        let board = DeskBoard(assignment: ["D1": Agent(id: "alice")])
        #expect(DeskSummary.activeCount(["D1", "D2"], board: board) == 1)
    }
}
